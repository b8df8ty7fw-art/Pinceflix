import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif
#if canImport(UIKit)
import UIKit
#endif

enum StremioClientError: LocalizedError {
    case invalidURL
    case badResponse(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "URL de manifeste invalide."
        case .badResponse(let code): return "Erreur serveur HTTP \(code)."
        }
    }
}

final class StremioClient {
    static let shared = StremioClient()
    private let session: URLSession
    private let directUrlLock = NSLock()
    private var directUrlCache: [String: (ts: TimeInterval, url: URL)] = [:]
    private var directUrlInFlight: Set<String> = []
    private let directorMetaLock = NSLock()
    private var directorMovieMetaCache: [Int: (runtime: Int, colId: Int?, colName: String?)] = [:]

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        config.httpMaximumConnectionsPerHost = 8
        self.session = URLSession(configuration: config)
    }

    /// Retourne l'URL AllDebrid CDN directe déjà pré-résolue (< 5 min), sinon l'URL d'origine.
    func cachedDirectURL(for url: URL) -> URL {
        let key = url.absoluteString
        directUrlLock.lock()
        let hit = directUrlCache[key]
        directUrlLock.unlock()
        if let hit, Date().timeIntervalSince1970 - hit.ts < 300 {
            return hit.url
        }
        return url
    }

    /// Suit en 1 requête Range=0-0 les redirections 301/302 (AIOStreams -> AllDebrid CDN) pour supprimer toute latence au lancement !
    func resolveDirectAllDebridURL(for url: URL, allowHttpLiveTv: Bool = false) async -> URL {
        let key = url.absoluteString
        let cached = cachedDirectURL(for: url)
        if cached.absoluteString != key {
            return cached
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 7
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        do {
            let (_, resp) = try await session.data(for: req)
            if let finalURL = resp.url {
                let probe = StremioStream(name: nil, title: nil, description: nil, url: finalURL.absoluteString)
                if probe.isSafeDirectStream(allowHttpLiveTv: allowHttpLiveTv) {
                    directUrlLock.lock()
                    directUrlCache[key] = (Date().timeIntervalSince1970, finalURL)
                    directUrlLock.unlock()
                    return finalURL
                }
            }
        } catch {}
        return url
    }

    /// Pré-résout silencieusement les 2 meilleures sources sur la fiche (avant le clic Lecture) pour un démarrage Direct Play style Nuvio.
    func preResolveDirectURLs(_ urls: [URL]) {
        for u in urls.prefix(2) {
            let key = u.absoluteString
            directUrlLock.lock()
            let fresh = directUrlCache[key].map { Date().timeIntervalSince1970 - $0.ts < 240 } ?? false
            let busy = directUrlInFlight.contains(key)
            if !fresh && !busy {
                directUrlInFlight.insert(key)
            }
            directUrlLock.unlock()
            if fresh || busy { continue }
            Task.detached(priority: .utility) {
                _ = await StremioClient.shared.resolveDirectAllDebridURL(for: u, allowHttpLiveTv: false)
                self.directUrlLock.lock()
                self.directUrlInFlight.remove(key)
                self.directUrlLock.unlock()
            }
        }
    }

    func baseURL(from manifestURL: String) -> String {
        let trimmed = manifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("/manifest.json") {
            return String(trimmed.dropLast("/manifest.json".count))
        }
        if trimmed.hasSuffix("/") {
            return String(trimmed.dropLast())
        }
        return trimmed
    }

    private func fetch<T: Decodable>(_ urlString: String) async throws -> T {
        guard let url = URL(string: urlString) else { throw StremioClientError.invalidURL }
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw StremioClientError.badResponse(http.statusCode)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func fetchManifest(manifestURL: String) async throws -> StremioManifest {
        let trimmed = manifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = trimmed.hasSuffix("/manifest.json") ? trimmed : "\(baseURL(from: trimmed))/manifest.json"
        return try await fetch(full)
    }

    /// Détecte tout titre/synopsis d'erreur injecté par un addon (ex. « [❌] AIOStreams - Noplay - Error », « ratelimit überschritten »).
    static func isPoisonedAddonTitle(_ raw: String?) -> Bool {
        let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return false }
        if s.contains("❌") || s.contains("⛔") || s.contains("🚫") { return true }
        let low = s.lowercased()
        let badTokens = [
            "aiostreams", "noplay", "stremthru", "mediafusion", "torrentio", "elfhosted",
            "ratelimit", "rate limit", "rate_limit", "überschritten", "uberschritten",
            "too many requests", "quota exceeded", "addon error", "service unavailable",
            "bad gateway", "gateway timeout", "[error]", "[err]", "[erreur]"
        ]
        if badTokens.contains(where: { low.contains($0) }) { return true }
        if low.hasSuffix(" - error") || low.hasSuffix(" - erreur") || low.hasSuffix(" - failed") { return true }
        return false
    }

    static func isPoisonedAddonDescription(_ raw: String?) -> Bool {
        let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count <= 340 else { return false }
        if s.contains("❌") || s.contains("⛔") || s.contains("🚫") { return true }
        let low = s.lowercased()
        let badTokens = [
            "ratelimit", "rate limit", "rate_limit", "überschritten", "uberschritten",
            "too many requests", "quota exceeded", "aiostreams", "noplay", "addon error",
            "failed to fetch", "service unavailable", "bad gateway", "gateway timeout",
            "http 429", "http 502", "http 503", "http 504", "please try again later"
        ]
        return badTokens.contains(where: { low.contains($0) })
    }

    static func isPoisonedAddonMeta(_ meta: MetaDetail?) -> Bool {
        guard let meta else { return true }
        if isPoisonedAddonTitle(meta.name) { return true }
        if (meta.videos?.isEmpty ?? true) && isPoisonedAddonDescription(meta.description) { return true }
        return false
    }

    func fetchCatalog(base: String, type: String, catalogId: String, search: String? = nil) async throws -> [MetaPreview] {
        let encodedId = catalogId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? catalogId
        let url: String
        if let search, !search.isEmpty {
            let encodedQ = search.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? search
            url = "\(base)/catalog/\(type)/\(encodedId)/search=\(encodedQ).json"
        } else {
            url = "\(base)/catalog/\(type)/\(encodedId).json"
        }
        let resp: CatalogResponse = try await fetch(url)
        return (resp.metas ?? []).filter { !Self.isPoisonedAddonTitle($0.name) }
    }

    private static let publicTmdbAddonBase = "https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D"

    func fetchMeta(base: String, type: String, id: String) async throws -> MetaDetail? {
        let encodedId = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        var candidateURLs: [String] = []
        if !base.isEmpty {
            candidateURLs.append("\(base)/meta/\(type)/\(encodedId).json")
        }
        candidateURLs.append("\(Self.publicTmdbAddonBase)/meta/\(type)/\(encodedId).json")
        if id.hasPrefix("tt") {
            candidateURLs.append("https://v3-cinemeta.strem.io/meta/\(type)/\(encodedId).json")
        }
        for url in candidateURLs {
            if let resp: MetaResponse = try? await fetch(url),
               let meta = resp.meta,
               !Self.isPoisonedAddonMeta(meta) {
                return meta
            }
        }
        return nil
    }

    /// Résolution fiable multi-sources (TMDB API FR -> AIOStreams -> TMDB Public FR -> Cinemeta)
    /// pour ne jamais afficher un ID brut (`tmdb:12345`) ni un cadre noir dans « Reprendre la lecture ».
    func resolveMetaPreview(base: String?, type: String, id: String, apiKey: String?) async -> MetaPreview? {
        let normalizedType = (type == "movie") ? "movie" : "series"
        let cleanId = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanId.isEmpty else { return nil }

        // 1) TMDB API directe en français si une clé TMDB est configurée (profil ou globale ou synchronisée Nuvio)
        if let rawKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !rawKey.isEmpty {
            if let fromTmdb = await fetchPreviewFromTMDBAPI(type: normalizedType, id: cleanId, apiKey: rawKey) {
                return fromTmdb
            }
        }

        // 2) Addon AIOStreams actif (/meta/{type}/{id}.json)
        if let base, !base.isEmpty,
           let meta = try? await fetchMeta(base: base, type: normalizedType, id: cleanId),
           !MetaPreview.looksLikeRawID(meta.name, id: cleanId),
           let poster = meta.poster, !poster.isEmpty {
            let canonId = (meta.imdb_id?.hasPrefix("tt") == true) ? meta.imdb_id! : cleanId
            return MetaPreview(
                id: canonId,
                type: normalizedType,
                name: meta.name,
                poster: poster,
                background: meta.background,
                description: meta.description,
                releaseInfo: meta.releaseInfo,
                imdbRating: meta.imdbRating,
                genres: Self.translateGenres(meta.genres)
            )
        }

        // 3) Résolveur public TMDB-Addon FR (résout instantanément `tmdb:...` ET `tt...` sans clé API !)
        let tmdbLookupId: String = {
            if cleanId.hasPrefix("tmdb:") || cleanId.hasPrefix("tt") { return cleanId }
            if cleanId.allSatisfy(\.isNumber) { return "tmdb:\(cleanId)" }
            return cleanId
        }()
        if tmdbLookupId.hasPrefix("tmdb:") || tmdbLookupId.hasPrefix("tt") {
            let encoded = tmdbLookupId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tmdbLookupId
            let publicURL = "\(Self.publicTmdbAddonBase)/meta/\(normalizedType)/\(encoded).json"
            if let resp: MetaResponse = try? await fetch(publicURL),
               let meta = resp.meta,
               !MetaPreview.looksLikeRawID(meta.name, id: cleanId) {
                let poster = meta.poster ?? meta.background
                if let poster, !poster.isEmpty {
                    let canonId = (meta.imdb_id?.hasPrefix("tt") == true) ? meta.imdb_id! : cleanId
                    return MetaPreview(
                        id: canonId,
                        type: normalizedType,
                        name: meta.name,
                        poster: poster,
                        background: meta.background,
                        description: meta.description,
                        releaseInfo: meta.releaseInfo,
                        imdbRating: meta.imdbRating,
                        genres: Self.translateGenres(meta.genres)
                    )
                }
            }
        }

        // 4) Repli Cinemeta + Metahub pour les identifiants IMDb `tt...`
        if cleanId.hasPrefix("tt") {
            let encoded = cleanId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanId
            let cmURL = "https://v3-cinemeta.strem.io/meta/\(normalizedType)/\(encoded).json"
            if let resp: MetaResponse = try? await fetch(cmURL),
               let meta = resp.meta,
               !MetaPreview.looksLikeRawID(meta.name, id: cleanId) {
                let poster = (meta.poster?.isEmpty == false)
                    ? meta.poster
                    : "https://images.metahub.space/poster/medium/\(cleanId)/img"
                return MetaPreview(
                    id: cleanId,
                    type: normalizedType,
                    name: meta.name,
                    poster: poster,
                    background: meta.background ?? "https://images.metahub.space/background/medium/\(cleanId)/img",
                    description: meta.description,
                    releaseInfo: meta.releaseInfo,
                    imdbRating: meta.imdbRating,
                    genres: Self.translateGenres(meta.genres)
                )
            }
        }

        return nil
    }

    /// Résout également une fiche complète (y compris `imdb_id`) via `tmdb.elfhosted.com` pour les items `tmdb:...`
    func fetchPublicTMDBMeta(type: String, id: String) async -> MetaDetail? {
        let normalizedType = (type == "movie") ? "movie" : "series"
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let url = "\(Self.publicTmdbAddonBase)/meta/\(normalizedType)/\(encoded).json"
        return (try? await fetch(url) as MetaResponse)?.meta
    }

    private func fetchPreviewFromTMDBAPI(type: String, id: String, apiKey: String) async -> MetaPreview? {
        let isMovie = (type == "movie")
        var tmdbNumericId: Int?
        if id.hasPrefix("tmdb:") {
            tmdbNumericId = Int(id.dropFirst(5))
        } else if id.allSatisfy(\.isNumber) {
            tmdbNumericId = Int(id)
        } else if id.hasPrefix("tt") {
            let findURL = "https://api.themoviedb.org/3/find/\(id)?api_key=\(apiKey)&external_source=imdb_id&language=fr-FR"
            if let find: TMDBFindResponse = try? await fetch(findURL) {
                tmdbNumericId = isMovie ? find.movie_results?.first?.id : find.tv_results?.first?.id
            }
        }
        guard let tid = tmdbNumericId else { return nil }
        let endpoint = isMovie ? "movie" : "tv"
        let detURL = "https://api.themoviedb.org/3/\(endpoint)/\(tid)?api_key=\(apiKey)&language=fr-FR&append_to_response=external_ids"
        guard let det: TMDBDetailResponse = try? await fetch(detURL) else { return nil }
        let title = (det.title ?? det.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let poster = det.poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" }
        let bg = det.backdrop_path.map { "https://image.tmdb.org/t/p/w1280\($0)" }
        let year = String((det.release_date ?? det.first_air_date ?? "").prefix(4))
        let canonId: String = {
            if let ext = det.external_ids?.imdb_id, ext.hasPrefix("tt") { return ext }
            if let direct = det.imdb_id, direct.hasPrefix("tt") { return direct }
            return id
        }()
        return MetaPreview(
            id: canonId,
            type: type,
            name: title,
            poster: poster ?? bg,
            background: bg,
            description: det.overview,
            releaseInfo: year.isEmpty ? nil : year,
            imdbRating: nil,
            genres: det.genres?.map(\.name)
        )
    }

    private var streamsCache: [String: (ts: Date, items: [StremioStream])] = [:]
    private var subsCache: [String: (ts: Date, items: [StremioSubtitle])] = [:]

    func fetchStreams(base: String, type: String, id: String) async throws -> [StremioStream] {
        let cacheKey = "\(base)|\(type)|\(id)"
        if let hit = streamsCache[cacheKey], Date().timeIntervalSince(hit.ts) < 300, !hit.items.isEmpty {
            return hit.items
        }
        let encodedId = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let url = "\(base)/stream/\(type)/\(encodedId).json"
        let resp: StreamsResponse = try await fetch(url)
        let allowHttpLiveTv = type.lowercased() == "tv"
        let valid = (resp.streams ?? []).filter { $0.isSafeDirectStream(allowHttpLiveTv: allowHttpLiveTv) && $0.playableURL != nil }
        if !valid.isEmpty {
            streamsCache[cacheKey] = (Date(), valid)
        }
        return valid
    }

    func fetchSubtitles(base: String, type: String, id: String) async throws -> [StremioSubtitle] {
        let cacheKey = "\(base)|\(type)|\(id)"
        if let hit = subsCache[cacheKey], Date().timeIntervalSince(hit.ts) < 300 {
            return hit.items
        }
        let encodedId = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let url = "\(base)/subtitles/\(type)/\(encodedId).json"
        var list = (try? await fetch(url) as SubtitlesResponse)?.subtitles ?? []

        // Complément automatique OpenSubtitles v3 public si aucun sous-titre FR trouvé via l'addon
        if !list.contains(where: \.isFrench), id.hasPrefix("tt") {
            let osURL = "https://opensubtitles-v3.strem.io/subtitles/\(type)/\(encodedId).json"
            if let osResp: SubtitlesResponse = try? await fetch(osURL),
               let osSubs = osResp.subtitles {
                let frOnly = osSubs.filter(\.isFrench)
                let existing = Set(list.map(\.url))
                list.append(contentsOf: frOnly.filter { !existing.contains($0.url) })
            }
        }

        let sorted = list.sorted { lhs, rhs in
            if lhs.isFrench != rhs.isFrench { return lhs.isFrench }
            return lhs.id < rhs.id
        }
        subsCache[cacheKey] = (Date(), sorted)
        return sorted
    }

    private var cachedGatewayURL: String?

    func downloadSubtitleText(from urlString: String) async throws -> String {
        guard let url = URL(string: urlString) else { throw StremioClientError.invalidURL }
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw StremioClientError.badResponse(http.statusCode)
        }
        // Si le serveur distant renvoie un fichier compressé gzip (0x1f 0x8b), passer par /proxy/sub
        if data.count >= 2, data[data.startIndex] == 0x1F, data[data.index(after: data.startIndex)] == 0x8B,
           let gw = await fetchGatewayURL(),
           !urlString.hasPrefix(gw),
           var comps = URLComponents(string: "\(gw)/proxy/sub") {
            comps.queryItems = [URLQueryItem(name: "url", value: urlString)]
            if let proxyURL = comps.url,
               let (pData, pResp) = try? await session.data(from: proxyURL),
               let pHttp = pResp as? HTTPURLResponse, (200...299).contains(pHttp.statusCode),
               let pStr = String(data: pData, encoding: .utf8) {
                return pStr
            }
        }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let cp1252 = String(data: data, encoding: .windowsCP1252) {
            return cp1252
        }
        if let latin1 = String(data: data, encoding: .isoLatin1) {
            return latin1
        }
        return String(decoding: data, as: UTF8.self)
    }

    func fetchGatewayURL() async -> String? {
        if let cachedGatewayURL { return cachedGatewayURL }
        let defaultCloud = ""
        guard let url = URL(string: "https://b8df8ty7fw-art.github.io/PirateFlix/gateway.json?ts=\(Int(Date().timeIntervalSince1970))") else {
            cachedGatewayURL = defaultCloud
            return defaultCloud
        }
        if let resp: GatewayConfig = try? await fetch(url.absoluteString) {
            let clean = (resp.remuxUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.hasPrefix("https://") {
                let trimmed = clean.hasSuffix("/") ? String(clean.dropLast()) : clean
                cachedGatewayURL = trimmed
                return trimmed
            }
        }
        cachedGatewayURL = defaultCloud
        return defaultCloud
    }

    func extractEmbeddedSubtitlesViaGateway(streamURL: String) async -> [StremioSubtitle] {
        guard let gw = await fetchGatewayURL(),
              var comps = URLComponents(string: "\(gw)/sub/extract") else { return [] }
        comps.queryItems = [URLQueryItem(name: "url", value: streamURL)]
        guard let reqURL = comps.url else { return [] }

        // Jusqu'à 2 essais avec timeout 35s pour absorber un réveil à froid du serveur Cloud gratuit
        for attempt in 0..<2 {
            var req = URLRequest(url: reqURL)
            req.timeoutInterval = 35
            req.cachePolicy = .reloadIgnoringLocalCacheData
            if let (data, response) = try? await session.data(for: req),
               let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let resp = try? JSONDecoder().decode(SubExtractResponse.self, from: data),
               resp.ok == true,
               let tracks = resp.subtitleTracks, !tracks.isEmpty {
                return tracks.map { tr in
                    StremioSubtitle(
                        id: "mkv_\(tr.index)",
                        url: "\(gw)\(tr.url)",
                        lang: tr.label
                    )
                }
            }
            if attempt == 0 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        return []
    }

    /// Enrichit n'importe quelle fiche aperçu (Au hasard, Carrousel Hero, etc.) avec son titre, synopsis et genres en français.
    func enrichPreviewFrench(_ item: MetaPreview, apiKey: String?) async -> MetaPreview {
        if let resolved = await resolveMetaPreview(base: nil, type: item.type, id: item.id, apiKey: apiKey) {
            return MetaPreview(
                id: item.id,
                type: item.type,
                name: MetaPreview.looksLikeRawID(resolved.name, id: item.id) ? item.name : resolved.name,
                poster: resolved.poster ?? item.poster,
                background: resolved.background ?? item.background,
                description: (resolved.description?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? resolved.description
                    : item.description,
                releaseInfo: resolved.releaseInfo ?? item.releaseInfo,
                imdbRating: item.imdbRating ?? resolved.imdbRating,
                genres: (resolved.genres?.isEmpty == false ? Self.translateGenres(resolved.genres) : Self.translateGenres(item.genres))
            )
        }
        return MetaPreview(
            id: item.id,
            type: item.type,
            name: item.name,
            poster: item.poster,
            background: item.background,
            description: item.description,
            releaseInfo: item.releaseInfo,
            imdbRating: item.imdbRating,
            genres: Self.translateGenres(item.genres)
        )
    }

    // MARK: - Formatage durée film & statut série FR (toutes plateformes Apple)
    static func formatMovieRuntimeFr(_ raw: String?) -> String? {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if let reHM = try? NSRegularExpression(pattern: #"(\d+)\s*h(?:\s*0*(\d+))?"#, options: [.caseInsensitive]),
           let match = reHM.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
           let hRange = Range(match.range(at: 1), in: s),
           let h = Int(s[hRange]) {
            let m: Int = {
                if match.range(at: 2).location != NSNotFound, let mRange = Range(match.range(at: 2), in: s) {
                    return Int(s[mRange]) ?? 0
                }
                return 0
            }()
            if h > 0 && m > 0 { return String(format: "%dh %02dmin", h, m) }
            if h > 0 { return "\(h)h" }
            if m > 0 { return "\(m) min" }
        }
        if let reM = try? NSRegularExpression(pattern: #"(\d+)\s*(?:min|m\b)?"#, options: [.caseInsensitive]),
           let match = reM.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
           let mRange = Range(match.range(at: 1), in: s),
           let total = Int(s[mRange]), total > 0, total < 1200 {
            let h = total / 60
            let m = total % 60
            if h > 0 && m > 0 { return String(format: "%dh %02dmin", h, m) }
            if h > 0 { return "\(h)h" }
            return "\(m) min"
        }
        return nil
    }

    static func normalizeSeriesStatusFr(_ rawStatus: String?, releaseInfo: String? = nil) -> (label: String, kind: String)? {
        let low = (rawStatus ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !low.isEmpty {
            if low.contains("cancel") || low.contains("annul") { return ("Annulée", "canceled") }
            if low.contains("return") || low.contains("continu") || low.contains("running") ||
               low.contains("in production") || low.contains("planned") || low.contains("development") ||
               low.contains("to be determined") || low.contains("ongoing") || low.contains("en cours") {
                return ("En cours", "ongoing")
            }
            if low.contains("ended") || low.contains("finish") || low.contains("complet") || low.contains("termin") {
                return ("Terminée", "ended")
            }
        }
        let rel = (releaseInfo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if rel.range(of: #"^\d{4}\s*[–-]\s*$"#, options: .regularExpression) != nil {
            return ("En cours", "ongoing")
        }
        return nil
    }

    // MARK: - Enrichissement TMDB en français (fr-FR) — fonctionne avec OU sans clé TMDB !
    func enrichFrench(meta: MetaDetail, apiKey: String?) async -> (detail: MetaDetail, streamId: String, tmdbId: Int?) {
        let translatedGenres = Self.translateGenres(meta.genres)
        let sanitizedInputName = Self.isPoisonedAddonTitle(meta.name) ? "" : meta.name
        let sanitizedInputDesc = Self.isPoisonedAddonDescription(meta.description) ? nil : meta.description
        let baseDetail = MetaDetail(
            id: meta.id,
            type: meta.type,
            name: sanitizedInputName,
            poster: meta.poster,
            background: meta.background,
            description: sanitizedInputDesc,
            releaseInfo: meta.releaseInfo,
            imdbRating: meta.imdbRating,
            genres: translatedGenres,
            runtime: meta.runtime,
            videos: meta.videos,
            imdb_id: meta.imdb_id,
            original_language: Self.inferOriginalLanguage(raw: meta.original_language, country: meta.country, language: meta.language, id: meta.id),
            country: meta.country,
            language: meta.language,
            status: meta.status,
            numberOfSeasons: meta.numberOfSeasons,
            numberOfEpisodes: meta.numberOfEpisodes,
            rawReleaseInfo: meta.rawReleaseInfo ?? meta.releaseInfo
        )

        // 1) Si une clé TMDB personnelle est configurée, tenter l'API TMDB directe en fr-FR
        if let rawKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !rawKey.isEmpty {
            let isMovie = meta.type == "movie"
            var tmdbId: Int?
            let imdbId: String? = meta.id.hasPrefix("tt") ? meta.id : meta.imdb_id

            do {
                if meta.id.hasPrefix("tmdb:") {
                    tmdbId = Int(meta.id.dropFirst(5))
                } else if let imdb = imdbId {
                    let findURL = "https://api.themoviedb.org/3/find/\(imdb)?api_key=\(rawKey)&external_source=imdb_id&language=fr-FR"
                    let find: TMDBFindResponse = try await fetch(findURL)
                    tmdbId = isMovie ? find.movie_results?.first?.id : find.tv_results?.first?.id
                }

                if let resolvedTmdbId = tmdbId {
                    let endpoint = isMovie ? "movie" : "tv"
                    let detURL = "https://api.themoviedb.org/3/\(endpoint)/\(resolvedTmdbId)?api_key=\(rawKey)&language=fr-FR&append_to_response=external_ids"
                    let det: TMDBDetailResponse = try await fetch(detURL)
                    let resolvedImdb = imdbId ?? det.external_ids?.imdb_id ?? det.imdb_id

                    let rawRel = (det.release_date?.isEmpty == false ? det.release_date : nil) ?? (det.first_air_date?.isEmpty == false ? det.first_air_date : nil)
                    var enrichedVideos = baseDetail.videos
                    var resolvedStatus = (det.status?.isEmpty == false ? det.status : nil) ?? baseDetail.status
                    var resolvedRawRel = baseDetail.rawReleaseInfo
                    if meta.type != "movie", let imdb = resolvedImdb, imdb.hasPrefix("tt"),
                       (enrichedVideos?.isEmpty ?? true) || (resolvedStatus == nil) || (enrichedVideos?.contains(where: { $0.thumbnail == nil || $0.released == nil }) ?? false) {
                        if let cmResp: MetaResponse = try? await fetch("https://v3-cinemeta.strem.io/meta/series/\(imdb).json") {
                            if let cmVids = cmResp.meta?.videos, !cmVids.isEmpty {
                                enrichedVideos = Self.mergeFrenchEpisodes(base: enrichedVideos, french: cmVids)
                            }
                            if resolvedStatus == nil, let cmSt = cmResp.meta?.status, !cmSt.isEmpty {
                                resolvedStatus = cmSt
                            }
                            if resolvedRawRel == nil, let cmRel = cmResp.meta?.releaseInfo, !cmRel.isEmpty {
                                resolvedRawRel = cmRel
                            }
                        }
                    }

                    let rawDesc = (det.overview?.isEmpty == false ? det.overview : nil) ?? baseDetail.description
                    let frDesc: String? = if let d = rawDesc, Self.needsFrenchTranslation(d) {
                        await translateToFrench(d)
                    } else {
                        rawDesc
                    }
                    let resolvedRuntime: String? = {
                        if isMovie, let rt = det.runtime, rt > 0 { return "\(rt) min" }
                        return baseDetail.runtime
                    }()

                    let frDetail = MetaDetail(
                        id: meta.id,
                        type: meta.type,
                        name: det.title ?? det.name ?? baseDetail.name,
                        poster: det.poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" } ?? baseDetail.poster,
                        background: det.backdrop_path.map { "https://image.tmdb.org/t/p/w1280\($0)" } ?? baseDetail.background,
                        description: frDesc,
                        releaseInfo: Self.formatFrenchDate(rawRel) ?? baseDetail.releaseInfo,
                        imdbRating: baseDetail.imdbRating,
                        genres: (det.genres?.isEmpty == false ? det.genres?.map(\.name) : nil) ?? translatedGenres,
                        runtime: resolvedRuntime,
                        videos: enrichedVideos,
                        imdb_id: resolvedImdb,
                        original_language: Self.inferOriginalLanguage(
                            raw: det.original_language ?? meta.original_language,
                            country: det.origin_country?.first ?? meta.country,
                            language: meta.language,
                            id: meta.id
                        ),
                        country: det.origin_country?.first ?? meta.country,
                        language: meta.language,
                        status: resolvedStatus,
                        numberOfSeasons: det.number_of_seasons ?? baseDetail.numberOfSeasons,
                        numberOfEpisodes: det.number_of_episodes ?? baseDetail.numberOfEpisodes,
                        rawReleaseInfo: resolvedRawRel
                    )
                    return (frDetail, resolvedImdb ?? meta.id, resolvedTmdbId)
                }
            } catch {
                // Repli automatique vers le résolveur public TMDB FR ci-dessous
            }
        }

        // 2) Résolveur public TMDB FR (`tmdb.elfhosted.com` en fr-FR, zéro clé requise) :
        // traduit titres, synopsis, genres ET titres/résumés des épisodes pour `tt...` ET `tmdb:...` !
        if meta.id.hasPrefix("tt") || meta.id.hasPrefix("tmdb:") {
            if let pub = await fetchPublicTMDBMeta(type: meta.type, id: meta.id), !Self.isPoisonedAddonMeta(pub) {
                var mergedVideos = Self.mergeFrenchEpisodes(base: baseDetail.videos, french: pub.videos)
                let streamId = pub.imdb_id ?? meta.imdb_id ?? meta.id
                var mergedRuntime = pub.runtime ?? baseDetail.runtime
                var mergedStatus = pub.status ?? baseDetail.status
                var mergedRawRel = pub.releaseInfo ?? baseDetail.rawReleaseInfo
                if meta.type != "movie", streamId.hasPrefix("tt"),
                   (mergedVideos?.isEmpty ?? true) || (mergedStatus == nil) || (mergedVideos?.contains(where: { $0.thumbnail == nil || $0.released == nil }) ?? false) {
                    if let cmResp: MetaResponse = try? await fetch("https://v3-cinemeta.strem.io/meta/series/\(streamId).json") {
                        if let cmVids = cmResp.meta?.videos, !cmVids.isEmpty {
                            mergedVideos = Self.mergeFrenchEpisodes(base: mergedVideos, french: cmVids)
                        }
                        if mergedStatus == nil, let cmSt = cmResp.meta?.status, !cmSt.isEmpty {
                            mergedStatus = cmSt
                        }
                        if mergedRawRel == nil, let cmRel = cmResp.meta?.releaseInfo, !cmRel.isEmpty {
                            mergedRawRel = cmRel
                        }
                    }
                } else if meta.type == "movie", Self.formatMovieRuntimeFr(mergedRuntime) == nil, streamId.hasPrefix("tt") {
                    if let cmResp: MetaResponse = try? await fetch("https://v3-cinemeta.strem.io/meta/movie/\(streamId).json"),
                       let cmRt = cmResp.meta?.runtime, !cmRt.isEmpty {
                        mergedRuntime = cmRt
                    }
                }
                if meta.type != "movie", mergedStatus == nil, streamId.hasPrefix("tt") {
                    let imdbBase = String(streamId.split(separator: ":").first ?? Substring(streamId))
                    if let tvm: TVMazeStatusLookup = try? await fetch("https://api.tvmaze.com/lookup/shows?imdb=\(imdbBase)"),
                       let st = tvm.status, !st.isEmpty {
                        mergedStatus = st
                    }
                }
                let rawPubDesc = (pub.description?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? pub.description : nil) ?? baseDetail.description
                let frPubDesc: String? = if let d = rawPubDesc, Self.needsFrenchTranslation(d) {
                    await translateToFrench(d)
                } else {
                    rawPubDesc
                }
                let merged = MetaDetail(
                    id: meta.id,
                    type: meta.type,
                    name: MetaPreview.looksLikeRawID(pub.name, id: meta.id) ? baseDetail.name : pub.name,
                    poster: pub.poster ?? baseDetail.poster,
                    background: pub.background ?? baseDetail.background,
                    description: frPubDesc,
                    releaseInfo: Self.formatFrenchDate(pub.releaseInfo) ?? pub.releaseInfo ?? baseDetail.releaseInfo,
                    imdbRating: baseDetail.imdbRating ?? pub.imdbRating,
                    genres: (pub.genres?.isEmpty == false ? Self.translateGenres(pub.genres) : nil) ?? translatedGenres,
                    runtime: mergedRuntime,
                    videos: mergedVideos,
                    imdb_id: pub.imdb_id ?? meta.imdb_id,
                    original_language: Self.inferOriginalLanguage(
                        raw: pub.original_language ?? meta.original_language,
                        country: pub.country ?? meta.country,
                        language: pub.language ?? meta.language,
                        id: meta.id
                    ),
                    country: pub.country ?? meta.country,
                    language: pub.language ?? meta.language,
                    status: mergedStatus,
                    numberOfSeasons: baseDetail.numberOfSeasons,
                    numberOfEpisodes: baseDetail.numberOfEpisodes,
                    rawReleaseInfo: mergedRawRel
                )
                let tmdbNum = meta.id.hasPrefix("tmdb:") ? Int(meta.id.dropFirst(5)) : nil
                return (merged, streamId, tmdbNum)
            }
        }

        if let rawBaseDesc = baseDetail.description, Self.needsFrenchTranslation(rawBaseDesc) {
            let tr = await translateToFrench(rawBaseDesc)
            let translatedBase = MetaDetail(
                id: baseDetail.id,
                type: baseDetail.type,
                name: baseDetail.name,
                poster: baseDetail.poster,
                background: baseDetail.background,
                description: tr,
                releaseInfo: baseDetail.releaseInfo,
                imdbRating: baseDetail.imdbRating,
                genres: baseDetail.genres,
                runtime: baseDetail.runtime,
                videos: baseDetail.videos,
                imdb_id: baseDetail.imdb_id,
                original_language: baseDetail.original_language,
                country: baseDetail.country,
                language: baseDetail.language
            )
            return (translatedBase, meta.imdb_id ?? meta.id, nil)
        }

        return (baseDetail, meta.imdb_id ?? meta.id, nil)
    }

    private static func mergeFrenchEpisodes(base: [VideoEpisode]?, french: [VideoEpisode]?) -> [VideoEpisode]? {
        guard let base, !base.isEmpty else { return french }
        guard let french, !french.isEmpty else { return base }
        var frMap: [String: VideoEpisode] = [:]
        for ep in french {
            if let s = ep.season, let e = ep.episode {
                frMap["\(s):\(e)"] = ep
            }
        }
        return base.map { ep in
            guard let s = ep.season, let e = ep.episode, let fr = frMap["\(s):\(e)"] else { return ep }
            let frTitle = (fr.title?.isEmpty == false ? fr.title : nil) ?? (fr.name?.isEmpty == false ? fr.name : nil)
            let frOverview = (fr.overview?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? fr.overview : nil
            return VideoEpisode(
                id: ep.id,
                title: frTitle ?? ep.title,
                name: frTitle ?? ep.name,
                season: ep.season,
                episode: ep.episode,
                released: ep.released ?? fr.released,
                overview: frOverview ?? ep.overview,
                thumbnail: ep.thumbnail ?? fr.thumbnail
            )
        }
    }

    private actor TvMazeCacheStore {
        private var cache: [String: [[String: Any]]] = [:]
        func get(_ imdb: String) -> [[String: Any]]? { cache[imdb] }
        func set(_ imdb: String, eps: [[String: Any]]) { cache[imdb] = eps }
    }
    private static let tvMazeStore = TvMazeCacheStore()

    func fetchTvMazeSeasonMap(imdbId: String, season: Int) async -> [Int: TMDBFrenchEpisode] {
        let clean = imdbId.components(separatedBy: ":").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard clean.hasPrefix("tt") else { return [:] }
        var allEps: [[String: Any]]
        if let cached = await Self.tvMazeStore.get(clean) {
            allEps = cached
        } else {
            allEps = []
            if let showTxt = await fetchRawString("https://api.tvmaze.com/lookup/shows?imdb=\(clean)"),
               let showData = showTxt.data(using: .utf8),
               let showObj = try? JSONSerialization.jsonObject(with: showData) as? [String: Any],
               let showId = showObj["id"] as? Int, showId > 0,
               let epsTxt = await fetchRawString("https://api.tvmaze.com/shows/\(showId)/episodes"),
               let epsData = epsTxt.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: epsData) as? [[String: Any]] {
                allEps = arr
            }
            await Self.tvMazeStore.set(clean, eps: allEps)
        }
        var map: [Int: TMDBFrenchEpisode] = [:]
        for o in allEps {
            guard let s = o["season"] as? Int, s == season,
                  let e = o["number"] as? Int, e > 0 else { continue }
            let nm = (o["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawSum = (o["summary"] as? String) ?? ""
            let sum = rawSum.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let air = (o["airdate"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rt = o["runtime"] as? Int
            map[e] = TMDBFrenchEpisode(
                episode_number: e,
                name: (nm?.isEmpty == false) ? nm : nil,
                overview: sum.isEmpty ? nil : sum,
                still_path: nil,
                runtime: rt,
                air_date: (air?.isEmpty == false) ? air : nil
            )
        }
        return map
    }

    func fetchSeasonFrench(tmdbId: Int, season: Int, apiKey: String?, imdbId: String? = nil) async -> [Int: TMDBFrenchEpisode] {
        var map: [Int: TMDBFrenchEpisode] = [:]
        if let rawKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !rawKey.isEmpty, tmdbId > 0 {
            let url = "https://api.themoviedb.org/3/tv/\(tmdbId)/season/\(season)?api_key=\(rawKey)&language=fr-FR"
            if let resp: TMDBSeasonResponse = try? await fetch(url) {
                for ep in (resp.episodes ?? []) {
                    if let num = ep.episode_number {
                        map[num] = ep
                    }
                }
            }
        }
        if map.isEmpty, let imdb = imdbId, !imdb.isEmpty {
            map = await fetchTvMazeSeasonMap(imdbId: imdb, season: season)
        }
        return map
    }

    // MARK: - Dernières sorties cinéma & plateformes streaming (Carrousel Hero 100 % FR avec ou sans clé TMDB)
    private struct TMDBImagesResponse: Decodable {
        struct ImageItem: Decodable {
            let file_path: String?
            let iso_639_1: String?
        }
        let logos: [ImageItem]?
    }

    private struct MetaLogoOnlyResponse: Decodable {
        struct M: Decodable {
            let logo: String?
            let imdb_id: String?
        }
        let meta: M?
    }

    private let logoCacheLock = NSLock()
    private var officialLogoCache: [String: String] = [:]

    func fetchOfficialLogo(for item: MetaPreview, apiKey: String?) async -> String? {
        if let existing = item.logo?.trimmingCharacters(in: .whitespacesAndNewlines), existing.hasPrefix("http") {
            logoCacheLock.lock(); officialLogoCache[item.uniqueKey] = existing; logoCacheLock.unlock()
            return existing
        }
        logoCacheLock.lock()
        let cached = officialLogoCache[item.uniqueKey]
        logoCacheLock.unlock()
        if let cached {
            return cached.isEmpty ? nil : cached
        }

        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isMovie = item.type.lowercased() == "movie"
        let endpoint = isMovie ? "movie" : "tv"

        func fetchTMDBLogo(tmdbId: Int) async -> String? {
            guard !key.isEmpty else { return nil }
            let url = "https://api.themoviedb.org/3/\(endpoint)/\(tmdbId)/images?api_key=\(key)&include_image_language=fr,en,null"
            guard let resp: TMDBImagesResponse = try? await fetch(url), let logos = resp.logos else { return nil }
            let valid = logos.filter {
                guard let fp = $0.file_path, !fp.isEmpty, !fp.lowercased().hasSuffix(".svg") else { return false }
                return true
            }
            let picked = valid.first(where: { $0.iso_639_1?.lowercased() == "fr" })
                ?? valid.first(where: { $0.iso_639_1?.lowercased() == "en" })
                ?? valid.first
            guard let fp = picked?.file_path else { return nil }
            return "https://image.tmdb.org/t/p/w500\(fp)"
        }

        var resolved: String? = nil
        let idLow = item.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if idLow.hasPrefix("tmdb:") {
            let numPart = idLow.dropFirst(5).split(separator: ":").first.map(String.init) ?? ""
            if let tid = Int(numPart) {
                resolved = await fetchTMDBLogo(tmdbId: tid)
                if resolved == nil {
                    let enc = item.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? item.id
                    let mType = isMovie ? "movie" : "series"
                    if let resp: MetaLogoOnlyResponse = try? await fetch("\(Self.publicTmdbAddonBase)/meta/\(mType)/\(enc).json") {
                        if let l = resp.meta?.logo, l.hasPrefix("http") {
                            resolved = l
                        } else if let imdb = resp.meta?.imdb_id, imdb.hasPrefix("tt") {
                            resolved = "https://images.metahub.space/logo/medium/\(imdb)/img"
                        }
                    }
                }
            }
        } else if idLow.hasPrefix("tt") {
            if !key.isEmpty {
                let findURL = "https://api.themoviedb.org/3/find/\(item.id)?api_key=\(key)&external_source=imdb_id&language=fr-FR"
                if let findResp: TMDBFindResponse = try? await fetch(findURL),
                   let tid = isMovie ? findResp.movie_results?.first?.id : findResp.tv_results?.first?.id {
                    resolved = await fetchTMDBLogo(tmdbId: tid)
                }
            }
            if resolved == nil {
                resolved = "https://images.metahub.space/logo/medium/\(item.id)/img"
            }
        }

        logoCacheLock.lock()
        officialLogoCache[item.uniqueKey] = resolved ?? ""
        logoCacheLock.unlock()
        return resolved
    }

    static func formatFrenchDate(_ raw: String?) -> String? {
        guard let clean = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else { return nil }
        let pattern = "^(\\d{4})-(\\d{2})-(\\d{2})"
        if let regex = try? NSRegularExpression(pattern: pattern),
           let m = regex.firstMatch(in: clean, range: NSRange(clean.startIndex..., in: clean)),
           let rY = Range(m.range(at: 1), in: clean),
           let rM = Range(m.range(at: 2), in: clean),
           let rD = Range(m.range(at: 3), in: clean),
           let mo = Int(clean[rM]), let d = Int(clean[rD]), (1...12).contains(mo), (1...31).contains(d) {
            let months = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."]
            return "\(d) \(months[mo]) \(clean[rY])"
        }
        return clean
    }

    static let streamingCatalogsBase = "https://7a82163c306e-stremio-netflix-catalog-addon.baby-beamup.club"

    static func shouldExcludeHomeCatalog(title: String, id: String = "") -> Bool {
        let blob = "\(title) \(id)".lowercased()
        let banned = [
            "vf cor", "vostfr cor", "bollywood", "hindi", "indien", "indian", "turc", "turkish",
            "russe", "russian", "polonais", "polish", "latino", "dublado",
            "adult", "xxx", "18+", "erotic", "hentai",
            "calendar", "last videos", "watchlist", "cinemeta search", "tmdb.search", "tmdb.year", "tmdb.language"
        ]
        return banned.contains { blob.contains($0) }
    }

    private static let kidsBlockedGenres: Set<String> = [
        "horreur", "horror", "thriller", "crime", "policier", "guerre", "war", "war & politics", "adult", "erotic", "18+"
    ]
    private static let kidsBlockedTitles: [String] = [
        "simpson", "south park", "rick and morty", "rick et morty", "family guy", "les griffin",
        "american dad", "bojack", "futurama", "invincible", "hazbin", "helluva", "archer",
        "big mouth", "solar opposites", "deadpool", "squid game", "game of thrones", "walking dead",
        "breaking bad", "euphoria", "the boys", "dexter", "dahmer", "saw ", "conjuring",
        "chainsaw man", "berserk", "attack on titan", "l'attaque des titans", "tokyo ghoul",
        "elfen lied", "goblin slayer", "vinland saga", "cyberpunk", "castlevania", "arcane",
        "sausage party", "ted ", "american pie", "hangover", "very bad trip",
        "joker", "terrifier", "scream", "halloween", "exorcist", "hannibal", "narcos", "peaky blinders"
    ]
    private static let adultAnimationTitles: [String] = [
        "simpson", "south park", "rick and morty", "rick et morty", "family guy", "les griffin",
        "american dad", "bojack", "futurama", "invincible", "hazbin", "helluva", "archer",
        "big mouth", "solar opposites", "disenchantment", "désenchantée", "bob's burgers",
        "king of the hill", "beavis", "robot chicken", "love, death", "arcane", "blue eye samurai",
        "castlevania", "harley quinn", "velma", "smiling friends", "primal", "scavengers reign",
        "vox machina", "creature commandos", "f is for family", "paradise pd", "final space",
        "sausage party", "fritz the cat", "heavy metal", "akira"
    ]
    private static let japaneseAnimeHints: [String] = [
        "dragon ball", "one piece", "naruto", "bleach", "jujutsu", "demon slayer", "kimetsu",
        "my hero academia", "boku no hero", "attack on titan", "attaque des titans", "shingeki",
        "frieren", "sousou", "chainsaw man", "hunter x hunter", "death note", "fullmetal",
        "solo leveling", "dandadan", "kaiju", "spy x family", "oshi no ko", "blue lock",
        "haikyu", "ippo", "jojo", "gintama", "evangelion", "cowboy bebop", "ghibli",
        "chihiro", "totoro", "mononoke", "your name", "suzume", "akira", "pokemon", "pokémon",
        "doraemon", "detective conan", "détective conan", "sailor moon", "saint seiya",
        "chevaliers du zodiaque", "sword art", "tokyo revengers", "dr. stone", "black clover",
        "fairy tail", "boruto", "vinland saga", "mob psycho", "one punch man", "overlord",
        "re:zero", "mushoku", "apothecary", "kusuriya", "sakamoto", "mashle", "wind breaker"
    ]

    static func tmdbGenreNameFr(_ id: Int) -> String? {
        switch id {
        case 28: return "Action"
        case 12: return "Aventure"
        case 16: return "Animation"
        case 35: return "Comédie"
        case 80: return "Crime"
        case 99: return "Documentaire"
        case 18: return "Drame"
        case 10751: return "Familial"
        case 14: return "Fantastique"
        case 36: return "Histoire"
        case 27: return "Horreur"
        case 10402: return "Musique"
        case 9648: return "Mystère"
        case 10749: return "Romance"
        case 878: return "Science-Fiction"
        case 10770: return "Téléfilm"
        case 53: return "Thriller"
        case 10752: return "Guerre"
        case 37: return "Western"
        case 10759: return "Action & Aventure"
        case 10762: return "Enfants"
        case 10765: return "Science-Fiction & Fantastique"
        case 10768: return "Guerre & Politique"
        default: return nil
        }
    }

    static func isAllowedInKidsMode(_ item: MetaPreview) -> Bool {
        let lowName = item.name.lowercased()
        if kidsBlockedTitles.contains(where: { lowName.contains($0) }) { return false }
        let lowGenres = (item.genres ?? []).map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
        if lowGenres.contains(where: { g in kidsBlockedGenres.contains(where: { b in g.contains(b) }) }) { return false }
        return true
    }

    private static func isLikelyJapaneseAnime(_ item: MetaPreview) -> Bool {
        let lowId = item.id.lowercased()
        if lowId.hasPrefix("kitsu:") || lowId.hasPrefix("mal:") { return true }
        let lowName = item.name.lowercased()
        if japaneseAnimeHints.contains(where: { lowName.contains($0) }) { return true }
        return item.name.unicodeScalars.contains { sc in
            (sc.value >= 0x3040 && sc.value <= 0x30FF) || (sc.value >= 0x4E00 && sc.value <= 0x9FFF)
        }
    }

    private static func isLikelyAdultWesternCartoon(_ item: MetaPreview) -> Bool {
        let lowName = item.name.lowercased()
        return adultAnimationTitles.contains(where: { lowName.contains($0) })
    }

    private func builtInTmdbSpecs(apiKey: String, kidsMode: Bool) -> [(id: String, title: String, type: String, baseUrl: String)] {
        let k = apiKey.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? apiKey
        if kidsMode {
            return [
                ("kids_anim_s", "Dessins animés pour enfants — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=16,10762&without_original_language=ja&without_genres=80,9648,10768&sort_by=popularity.desc"),
                ("kids_anim_m", "Dessins animés pour enfants — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=16,10751&without_original_language=ja&certification_country=FR&certification.lte=U&sort_by=popularity.desc"),
                ("kids_disney_m", "Disney+ — Films Jeunesse & Famille", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=337&with_genres=10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc"),
                ("kids_series_all", "Séries Jeunesse & Aventures", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=10762&without_genres=80,9648&sort_by=popularity.desc"),
                ("kids_family_m", "Films Famille & Aventure", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=10751&without_genres=27,53,80,10752&certification_country=FR&certification.lte=U&sort_by=popularity.desc"),
                ("kids_anime_m", "Animés japonais Jeunesse — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=16,10751&with_original_language=ja&certification_country=FR&certification.lte=U&sort_by=popularity.desc"),
                ("kids_anime_s", "Animés japonais Jeunesse — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=16,10762&with_original_language=ja&sort_by=popularity.desc"),
                ("kids_comedy_m", "Comédies Famille", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=35,10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc"),
                ("kids_doc_m", "Documentaires Nature & Animaux", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=99,10751&sort_by=popularity.desc")
            ]
        }
        return [
            ("builtin_trend_m", "Tendances — Films", "movie", "https://api.themoviedb.org/3/trending/movie/week?api_key=\(k)&language=fr-FR"),
            ("builtin_trend_s", "Tendances — Séries", "series", "https://api.themoviedb.org/3/trending/tv/week?api_key=\(k)&language=fr-FR"),
            ("builtin_toprated_m", "Les mieux notés — Films", "movie", "https://api.themoviedb.org/3/movie/top_rated?api_key=\(k)&language=fr-FR"),
            ("builtin_toprated_s", "Les mieux notées — Séries", "series", "https://api.themoviedb.org/3/tv/top_rated?api_key=\(k)&language=fr-FR"),
            ("builtin_nfx_m", "Netflix — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=8&sort_by=popularity.desc"),
            ("builtin_nfx_s", "Netflix — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=8&sort_by=popularity.desc"),
            ("builtin_amp_m", "Prime Video — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=119&sort_by=popularity.desc"),
            ("builtin_amp_s", "Prime Video — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=119&sort_by=popularity.desc"),
            ("builtin_dnp_m", "Disney+ — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=337&sort_by=popularity.desc"),
            ("builtin_dnp_s", "Disney+ — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=337&sort_by=popularity.desc"),
            ("builtin_atp_m", "Apple TV+ — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=350&sort_by=popularity.desc"),
            ("builtin_atp_s", "Apple TV+ — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=350&sort_by=popularity.desc"),
            ("builtin_hbm_m", "Max (HBO) — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=1899&sort_by=popularity.desc"),
            ("builtin_hbm_s", "Max (HBO) — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=1899&sort_by=popularity.desc"),
            ("builtin_cnp_m", "Canal+ — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=381&sort_by=popularity.desc"),
            ("builtin_cnp_s", "Canal+ — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=381&sort_by=popularity.desc"),
            ("builtin_pmp_m", "Paramount+ — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=531&sort_by=popularity.desc"),
            ("builtin_pmp_s", "Paramount+ — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&watch_region=FR&with_watch_providers=531&sort_by=popularity.desc"),
            // GENRES COMPLETS FILMS & SÉRIES (Horreur dédié + tous les thèmes !)
            ("builtin_horror_m", "Horreur — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=27&sort_by=popularity.desc"),
            ("builtin_horror_s", "Horreur — Séries", "series", "https://v3-cinemeta.strem.io/catalog/series/top/genre=Horror"),
            ("builtin_mystery_m", "Mystère & Suspense — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=9648&sort_by=popularity.desc"),
            ("builtin_mystery_s", "Mystère & Suspense — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=9648&sort_by=popularity.desc"),
            ("builtin_action_m", "Action — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=28&sort_by=popularity.desc"),
            ("builtin_adventure_m", "Aventure — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=12&sort_by=popularity.desc"),
            ("builtin_action_s", "Action & Aventure — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=10759&sort_by=popularity.desc"),
            ("builtin_thriller_m", "Thriller — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=53&sort_by=popularity.desc"),
            ("builtin_thriller_s", "Thriller — Séries", "series", "https://v3-cinemeta.strem.io/catalog/series/top/genre=Thriller"),
            ("builtin_crime_m", "Policier & Crime — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=80&sort_by=popularity.desc"),
            ("builtin_crime_s", "Policier & Crime — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=80&sort_by=popularity.desc"),
            ("builtin_scifi_m", "Science-Fiction — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=878&sort_by=popularity.desc"),
            ("builtin_fantasy_m", "Fantastique — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=14&sort_by=popularity.desc"),
            ("builtin_scifi_s", "Science-Fiction & Fantastique — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=10765&sort_by=popularity.desc"),
            ("builtin_comedy_m", "Comédie — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=35&sort_by=popularity.desc"),
            ("builtin_comedy_s", "Comédie — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=35&sort_by=popularity.desc"),
            ("builtin_drama_m", "Drame — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=18&sort_by=popularity.desc"),
            ("builtin_drama_s", "Drame — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=18&sort_by=popularity.desc"),
            ("builtin_romance_m", "Romance — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=10749&sort_by=popularity.desc"),
            ("builtin_romance_s", "Romance — Séries", "series", "https://v3-cinemeta.strem.io/catalog/series/top/genre=Romance"),
            ("builtin_kdrama_m", "K-Drama — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_original_language=ko&sort_by=popularity.desc"),
            ("builtin_kdrama_s", "K-Drama — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_original_language=ko&sort_by=popularity.desc"),
            ("builtin_arabic_s", "🌙 Séries Arabes & Ramadan (VO / VF)", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_original_language=ar&sort_by=popularity.desc"),
            ("builtin_arabic_m", "🌙 Films Arabes (VO / VF)", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_original_language=ar&sort_by=popularity.desc"),
            // ANIMÉS 100 % JAPONAIS UNIQUEMENT (with_original_language=ja)
            ("builtin_anime_m", "Animés japonais — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=16&with_original_language=ja&sort_by=popularity.desc"),
            ("builtin_anime_s", "Animés japonais — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=16&with_original_language=ja&sort_by=popularity.desc"),
            // DESSINS ANIMÉS SÉPARÉS : ENFANTS vs ADULTES vs TOUT PUBLIC
            ("builtin_kids_anim_m", "Dessins animés pour enfants — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=16,10751&without_original_language=ja&certification_country=FR&certification.lte=U&sort_by=popularity.desc"),
            ("builtin_kids_anim_s", "Dessins animés pour enfants — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=16,10762&without_original_language=ja&sort_by=popularity.desc"),
            ("builtin_adult_anim_s", "Dessins animés pour adultes — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=16&without_genres=10762&without_original_language=ja&sort_by=popularity.desc"),
            ("builtin_adult_anim_m", "Dessins animés pour adultes — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=16&without_genres=10751&without_original_language=ja&sort_by=popularity.desc"),
            ("builtin_cartoon_m", "Dessins animés — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=16&without_original_language=ja&sort_by=popularity.desc"),
            ("builtin_cartoon_s", "Dessins animés — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=16&without_original_language=ja&sort_by=popularity.desc"),
            ("builtin_french_m", "Cinéma Français — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_original_language=fr&sort_by=popularity.desc"),
            ("builtin_french_s", "Séries Françaises", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_original_language=fr&sort_by=popularity.desc"),
            ("builtin_family_m", "Famille — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=10751&sort_by=popularity.desc"),
            ("builtin_family_s", "Famille — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=10751&sort_by=popularity.desc"),
            ("builtin_history_m", "Histoire & Biopic — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=36&sort_by=popularity.desc"),
            ("builtin_war_m", "Guerre — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=10752&sort_by=popularity.desc"),
            ("builtin_war_s", "Guerre & Politique — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=10768&sort_by=popularity.desc"),
            ("builtin_western_m", "Western — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=37&sort_by=popularity.desc"),
            ("builtin_western_s", "Western — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=37&sort_by=popularity.desc"),
            ("builtin_music_m", "Musique — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=10402&sort_by=popularity.desc"),
            ("builtin_doc_m", "Documentaires — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=\(k)&language=fr-FR&with_genres=99&sort_by=popularity.desc"),
            ("builtin_doc_s", "Documentaires — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=99&sort_by=popularity.desc"),
            ("builtin_reality_s", "Téléréalité — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=\(k)&language=fr-FR&with_genres=10764&sort_by=popularity.desc")
        ]
    }

    private func builtInPublicSpecs(kidsMode: Bool) -> [(id: String, title: String, type: String, baseCatalogUrl: String, filterKind: String)] {
        if kidsMode {
            return [
                ("kids_anim_s", "Dessins animés pour enfants — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Kids", "kids_safe"),
                ("kids_anim_m", "Dessins animés pour enfants — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Familial", "kids_safe"),
                ("kids_disney_m", "Disney+ — Films Jeunesse & Famille", "movie", "\(Self.streamingCatalogsBase)/catalog/movie/dnp", "kids_safe"),
                ("kids_series_all", "Séries Jeunesse & Famille", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Familial", "kids_safe"),
                ("kids_anime_m", "Animés japonais Jeunesse — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.language/genre=Japanese", "kids_anime"),
                ("kids_comedy_m", "Comédies Famille", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Com%C3%A9die", "kids_safe"),
                ("kids_doc_m", "Documentaires Nature & Découverte", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Documentaire", "kids_safe")
            ]
        }
        return [
            ("builtin_trend_m", "Tendances — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.trending", "none"),
            ("builtin_trend_s", "Tendances — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.trending", "none"),
            ("builtin_toprated_m", "Les mieux notés — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top", "none"),
            ("builtin_toprated_s", "Les mieux notées — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top", "none"),
            ("builtin_nfx_m", "Netflix — Films", "movie", "\(Self.streamingCatalogsBase)/catalog/movie/nfx", "none"),
            ("builtin_nfx_s", "Netflix — Séries", "series", "\(Self.streamingCatalogsBase)/catalog/series/nfx", "none"),
            ("builtin_amp_m", "Prime Video — Films", "movie", "\(Self.streamingCatalogsBase)/catalog/movie/amp", "none"),
            ("builtin_amp_s", "Prime Video — Séries", "series", "\(Self.streamingCatalogsBase)/catalog/series/amp", "none"),
            ("builtin_dnp_m", "Disney+ — Films", "movie", "\(Self.streamingCatalogsBase)/catalog/movie/dnp", "none"),
            ("builtin_dnp_s", "Disney+ — Séries", "series", "\(Self.streamingCatalogsBase)/catalog/series/dnp", "none"),
            ("builtin_atp_m", "Apple TV+ — Films", "movie", "\(Self.streamingCatalogsBase)/catalog/movie/atp", "none"),
            ("builtin_atp_s", "Apple TV+ — Séries", "series", "\(Self.streamingCatalogsBase)/catalog/series/atp", "none"),
            ("builtin_hbm_m", "Max (HBO) — Films", "movie", "\(Self.streamingCatalogsBase)/catalog/movie/hbm", "none"),
            ("builtin_hbm_s", "Max (HBO) — Séries", "series", "\(Self.streamingCatalogsBase)/catalog/series/hbm", "none"),
            // GENRES COMPLETS FILMS & SÉRIES (Horreur dédié + tous les thèmes !)
            ("builtin_horror_m", "Horreur — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Horreur", "none"),
            ("builtin_horror_s", "Horreur — Séries", "series", "https://v3-cinemeta.strem.io/catalog/series/top/genre=Horror", "none"),
            ("builtin_mystery_m", "Mystère & Suspense — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Myst%C3%A8re", "none"),
            ("builtin_mystery_s", "Mystère & Suspense — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Myst%C3%A8re", "none"),
            ("builtin_action_m", "Action — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Action", "none"),
            ("builtin_adventure_m", "Aventure — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Aventure", "none"),
            ("builtin_action_s", "Action & Aventure — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Action%20%26%20Adventure", "none"),
            ("builtin_thriller_m", "Thriller — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Thriller", "none"),
            ("builtin_thriller_s", "Thriller — Séries", "series", "https://v3-cinemeta.strem.io/catalog/series/top/genre=Thriller", "none"),
            ("builtin_crime_m", "Policier & Crime — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Crime", "none"),
            ("builtin_crime_s", "Policier & Crime — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Crime", "none"),
            ("builtin_scifi_m", "Science-Fiction — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Science-Fiction", "none"),
            ("builtin_fantasy_m", "Fantastique — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Fantastique", "none"),
            ("builtin_scifi_s", "Science-Fiction & Fantastique — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Science-Fiction%20%26%20Fantastique", "none"),
            ("builtin_comedy_m", "Comédie — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Com%C3%A9die", "none"),
            ("builtin_comedy_s", "Comédie — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Com%C3%A9die", "none"),
            ("builtin_drama_m", "Drame — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Drame", "none"),
            ("builtin_drama_s", "Drame — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Drame", "none"),
            ("builtin_romance_m", "Romance — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Romance", "none"),
            ("builtin_romance_s", "Romance — Séries", "series", "https://v3-cinemeta.strem.io/catalog/series/top/genre=Romance", "none"),
            ("builtin_kdrama_m", "K-Drama — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.language/genre=Korean", "none"),
            ("builtin_kdrama_s", "K-Drama — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.language/genre=Korean", "none"),
            ("builtin_arabic_s", "🌙 Séries Arabes & Ramadan (VO / VF)", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.language/genre=Arabic", "none"),
            ("builtin_arabic_m", "🌙 Films Arabes (VO / VF)", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.language/genre=Arabic", "none"),
            // ANIMÉS 100 % JAPONAIS UNIQUEMENT
            ("builtin_anime_m", "Animés japonais — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.language/genre=Japanese", "jp_anime"),
            ("builtin_anime_s", "Animés japonais — Séries", "series", "https://anime-kitsu.strem.fun/catalog/anime/kitsu-anime-trending", "none"),
            // DESSINS ANIMÉS SÉPARÉS : ENFANTS vs ADULTES vs TOUT PUBLIC
            ("builtin_kids_anim_m", "Dessins animés pour enfants — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Familial", "kids_safe"),
            ("builtin_kids_anim_s", "Dessins animés pour enfants — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Kids", "kids_safe"),
            ("builtin_adult_anim_s", "Dessins animés pour adultes — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Animation", "adult_cartoon"),
            ("builtin_adult_anim_m", "Dessins animés pour adultes — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Animation", "adult_cartoon"),
            ("builtin_cartoon_m", "Dessins animés — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Animation", "non_jp_cartoon"),
            ("builtin_cartoon_s", "Dessins animés — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Animation", "non_jp_cartoon"),
            ("builtin_french_m", "Cinéma Français — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.language/genre=French", "none"),
            ("builtin_french_s", "Séries Françaises", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.language/genre=French", "none"),
            ("builtin_family_m", "Famille — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Familial", "none"),
            ("builtin_family_s", "Famille — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Familial", "none"),
            ("builtin_history_m", "Histoire & Biopic — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Histoire", "none"),
            ("builtin_war_m", "Guerre — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Guerre", "none"),
            ("builtin_war_s", "Guerre & Politique — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=War%20%26%20Politics", "none"),
            ("builtin_western_m", "Western — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Western", "none"),
            ("builtin_western_s", "Western — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Western", "none"),
            ("builtin_music_m", "Musique — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Musique", "none"),
            ("builtin_doc_m", "Documentaires — Films", "movie", "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Documentaire", "none"),
            ("builtin_doc_s", "Documentaires — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Documentaire", "none"),
            ("builtin_reality_s", "Téléréalité — Séries", "series", "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Reality", "none")
        ]
    }

    private func applyPublicFilter(_ items: [MetaPreview], kind: String, kidsMode: Bool) -> [MetaPreview] {
        var list = items
        switch kind {
        case "kids_safe":
            list = list.filter { Self.isAllowedInKidsMode($0) }
        case "kids_anime":
            list = list.filter { item in
                Self.isAllowedInKidsMode(item) && (Self.isLikelyJapaneseAnime(item) || (item.genres ?? []).contains { $0.lowercased().contains("anim") || $0.lowercased().contains("famil") })
            }
        case "jp_anime":
            list = list.filter { item in
                !Self.isLikelyAdultWesternCartoon(item) && (Self.isLikelyJapaneseAnime(item) || (item.genres ?? []).contains { $0.lowercased().contains("anim") })
            }
        case "non_jp_cartoon":
            list = list.filter { !Self.isLikelyJapaneseAnime($0) }
        case "adult_cartoon":
            let strict = list.filter { item in
                !Self.isLikelyJapaneseAnime(item) && (Self.isLikelyAdultWesternCartoon(item) || !(item.genres ?? []).contains { $0.lowercased().contains("famil") || $0.lowercased().contains("kids") || $0.lowercased().contains("enfant") })
            }
            list = strict.count >= 4 ? strict : list.filter { !Self.isLikelyJapaneseAnime($0) }
        default: break
        }
        if kidsMode { list = list.filter { Self.isAllowedInKidsMode($0) } }
        return list
    }

    private func paginatedPublicURL(_ baseCatalogUrl: String, skip: Int) -> String {
        if skip <= 0 { return "\(baseCatalogUrl).json" }
        if baseCatalogUrl.contains("/genre=") || baseCatalogUrl.contains("skip=") {
            return "\(baseCatalogUrl)&skip=\(skip).json"
        }
        return "\(baseCatalogUrl)/skip=\(skip).json"
    }

    func fetchBuiltInHomeRows(apiKey: String?, maxItems: Int = 42, kidsMode: Bool = false) async -> [HomeRow] {
        let rawKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        func dedupeLimit(_ items: [MetaPreview], limit: Int) -> [MetaPreview] {
            var seen = Set<String>()
            var out: [MetaPreview] = []
            for it in items {
                guard it.poster != nil || it.background != nil else { continue }
                if kidsMode && !Self.isAllowedInKidsMode(it) { continue }
                if seen.insert(it.uniqueKey).inserted {
                    out.append(it)
                    if out.count >= limit { break }
                }
            }
            return out
        }

        if !rawKey.isEmpty {
            let specs = builtInTmdbSpecs(apiKey: rawKey, kidsMode: kidsMode)
            return await withTaskGroup(of: (Int, HomeRow?).self) { group in
                for (idx, sp) in specs.enumerated() {
                    group.addTask {
                        var combined: [MetaPreview]
                        if !sp.baseUrl.contains("api.themoviedb.org") {
                            let u1 = self.paginatedPublicURL(sp.baseUrl, skip: 0)
                            let u2 = self.paginatedPublicURL(sp.baseUrl, skip: 20)
                            async let c1: CatalogResponse? = try? self.fetch(u1)
                            async let c2: CatalogResponse? = try? self.fetch(u2)
                            let raw = (await c1?.metas ?? []) + (await c2?.metas ?? [])
                            combined = dedupeLimit(raw, limit: maxItems)
                        } else {
                            async let p1: TMDBListResponse? = try? self.fetch("\(sp.baseUrl)&page=1")
                            async let p2: TMDBListResponse? = try? self.fetch("\(sp.baseUrl)&page=2")
                            let a = (await p1?.results ?? []).map { $0.toMetaPreview(type: sp.type) }
                            let b = (await p2?.results ?? []).map { $0.toMetaPreview(type: sp.type) }
                            combined = dedupeLimit(a + b, limit: maxItems)
                        }
                        if (sp.id == "builtin_arabic_s" || sp.id == "builtin_arabic_m") && combined.count < 10 {
                            let src = (sp.id == "builtin_arabic_s") ? CinephileAssistant.arabicSeriesPool : CinephileAssistant.arabicMoviesPool
                            let fb = src.map { (id, nm, yr, rt) in
                                MetaPreview(id: id, type: sp.type, name: nm, poster: "https://images.metahub.space/poster/medium/\(id)/img", background: "https://images.metahub.space/background/medium/\(id)/img", description: nil, releaseInfo: yr, imdbRating: rt, genres: ["Arabe & Ramadan"])
                            }
                            combined = dedupeLimit(combined + fb, limit: maxItems)
                        }
                        guard !combined.isEmpty else { return (idx, nil) }
                        return (idx, HomeRow(id: sp.id, title: sp.title, type: sp.type, items: combined))
                    }
                }
                var out: [(Int, HomeRow)] = []
                for await (idx, row) in group {
                    if let row { out.append((idx, row)) }
                }
                return out.sorted { $0.0 < $1.0 }.map(\.1)
            }
        }

        let pubSpecs = builtInPublicSpecs(kidsMode: kidsMode)
        return await withTaskGroup(of: (Int, HomeRow?).self) { group in
            for (idx, sp) in pubSpecs.enumerated() {
                group.addTask {
                    let u1 = self.paginatedPublicURL(sp.baseCatalogUrl, skip: 0)
                    let u2 = sp.baseCatalogUrl.contains(Self.streamingCatalogsBase) ? nil : self.paginatedPublicURL(sp.baseCatalogUrl, skip: 20)
                    async let p1: CatalogResponse? = try? self.fetch(u1)
                    async let p2: CatalogResponse? = {
                        guard let u2 else { return nil }
                        return try? await self.fetch(u2)
                    }()
                    let raw = (await p1?.metas ?? []) + (await p2?.metas ?? [])
                    let filtered = self.applyPublicFilter(raw, kind: sp.filterKind, kidsMode: kidsMode)
                    var combined = dedupeLimit(filtered, limit: maxItems)
                    if (sp.id == "builtin_arabic_s" || sp.id == "builtin_arabic_m") && combined.count < 10 {
                        let src = (sp.id == "builtin_arabic_s") ? CinephileAssistant.arabicSeriesPool : CinephileAssistant.arabicMoviesPool
                        let fb = src.map { (id, nm, yr, rt) in
                            MetaPreview(id: id, type: sp.type, name: nm, poster: "https://images.metahub.space/poster/medium/\(id)/img", background: "https://images.metahub.space/background/medium/\(id)/img", description: nil, releaseInfo: yr, imdbRating: rt, genres: ["Arabe & Ramadan"])
                        }
                        combined = dedupeLimit(combined + fb, limit: maxItems)
                    }
                    guard !combined.isEmpty else { return (idx, nil) }
                    return (idx, HomeRow(id: sp.id, title: sp.title, type: sp.type, items: combined))
                }
            }
            var out: [(Int, HomeRow)] = []
            for await (idx, row) in group {
                if let row { out.append((idx, row)) }
            }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    func fetchCollectionPage(rowId: String, type: String, page: Int, apiKey: String?, addonBaseUrl: String?, kidsMode: Bool = false) async -> [MetaPreview] {
        let safePage = max(1, page)
        let rawKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !rawKey.isEmpty {
            let spec = builtInTmdbSpecs(apiKey: rawKey, kidsMode: kidsMode).first(where: { $0.id == rowId })
                ?? builtInTmdbSpecs(apiKey: rawKey, kidsMode: false).first(where: { $0.id == rowId })
            if let spec {
                if !spec.baseUrl.contains("api.themoviedb.org") {
                    let skip = (safePage - 1) * 20
                    let u = paginatedPublicURL(spec.baseUrl, skip: skip)
                    let res: CatalogResponse? = try? await fetch(u)
                    let mapped = res?.metas ?? []
                    return kidsMode ? mapped.filter { Self.isAllowedInKidsMode($0) } : mapped
                }
                let res: TMDBListResponse? = try? await fetch("\(spec.baseUrl)&page=\(safePage)")
                let mapped = (res?.results ?? []).map { $0.toMetaPreview(type: spec.type) }
                return kidsMode ? mapped.filter { Self.isAllowedInKidsMode($0) } : mapped
            }
        }
        let pubSpec = builtInPublicSpecs(kidsMode: kidsMode).first(where: { $0.id == rowId })
            ?? builtInPublicSpecs(kidsMode: false).first(where: { $0.id == rowId })
        if let pubSpec {
            let skip = (safePage - 1) * 20
            let u = paginatedPublicURL(pubSpec.baseCatalogUrl, skip: skip)
            let res: CatalogResponse? = try? await fetch(u)
            return applyPublicFilter(res?.metas ?? [], kind: pubSpec.filterKind, kidsMode: kidsMode)
        }
        if let base = addonBaseUrl, !base.isEmpty, rowId.contains(":") {
            let catId = String(rowId.split(separator: ":", maxSplits: 1).last ?? "")
            let enc = catId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? catId
            let skip = (safePage - 1) * 20
            let u = skip > 0 ? "\(base)/catalog/\(type)/\(enc)/skip=\(skip).json" : "\(base)/catalog/\(type)/\(enc).json"
            if let res: CatalogResponse = try? await fetch(u), let fetchedMetas = res.metas, !fetchedMetas.isEmpty {
                return kidsMode ? fetchedMetas.filter { Self.isAllowedInKidsMode($0) } : fetchedMetas
            }
        }
        let skip = (safePage - 1) * 20
        let fbBase = kidsMode
            ? (type == "movie" ? "\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.top/genre=Familial" : "\(Self.publicTmdbAddonBase)/catalog/series/tmdb.top/genre=Kids")
            : "\(Self.publicTmdbAddonBase)/catalog/\(type)/tmdb.top"
        let res: CatalogResponse? = try? await fetch(paginatedPublicURL(fbBase, skip: skip))
        let metas = res?.metas ?? []
        return kidsMode ? metas.filter { Self.isAllowedInKidsMode($0) } : metas
    }

    static func todayParisIso() -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "Europe/Paris")
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: Date())
    }

    /// Top 10 Films / Top 10 Séries en France aujourd'hui, toutes plateformes confondues
    /// (Netflix, Prime Video, Disney+, Apple TV+, Max, Canal+, Paramount+, Crunchyroll, OCS/Ciné+ & cinéma),
    /// actualisé automatiquement chaque jour (fuseau Europe/Paris).
    func fetchTop10France(type: String, apiKey: String?, kidsMode: Bool = false) async -> [MetaPreview] {
        let isMovie = (type == "movie")
        let ep = isMovie ? "movie" : "tv"
        let providers = "8|119|337|350|1899|381|531|283|56"
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var order: [String] = []
        var scoreMap: [String: (MetaPreview, Double)] = [:]

        func addRanked(_ list: [MetaPreview], weight: Double) {
            for (idx, raw) in list.enumerated() {
                guard raw.poster != nil || raw.background != nil else { continue }
                if kidsMode && !Self.isAllowedInKidsMode(raw) { continue }
                let rankScore = Double(max(1, 25 - idx)) * weight
                let ratingVal = Double((raw.imdbRating ?? "").replacingOccurrences(of: ",", with: ".")) ?? 0
                let qualityBonus: Double = {
                    if ratingVal >= 7.6 { return 10.0 }
                    if ratingVal >= 6.8 { return 6.0 }
                    if ratingVal >= 6.0 { return 2.0 }
                    if ratingVal > 0 && ratingVal <= 5.3 { return -7.0 }
                    return 0.0
                }()
                let hasLatin = raw.name.unicodeScalars.contains { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }
                let langPenalty: Double = hasLatin ? 0.0 : -18.0
                let k = raw.uniqueKey
                if let prev = scoreMap[k] {
                    let best = (prev.0.poster == nil && raw.poster != nil) ? raw : prev.0
                    scoreMap[k] = (best, prev.1 + rankScore)
                } else {
                    order.append(k)
                    scoreMap[k] = (raw, rankScore + qualityBonus + langPenalty)
                }
            }
        }

        if !key.isEmpty {
            let trendUrl: String = kidsMode
                ? (isMovie
                    ? "https://api.themoviedb.org/3/discover/movie?api_key=\(key)&language=fr-FR&region=FR&with_genres=16,10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc"
                    : "https://api.themoviedb.org/3/discover/tv?api_key=\(key)&language=fr-FR&with_genres=10762&sort_by=popularity.desc")
                : "https://api.themoviedb.org/3/trending/\(ep)/day?api_key=\(key)&language=fr-FR"
            let frAllUrl: String = kidsMode
                ? (isMovie
                    ? "https://api.themoviedb.org/3/discover/movie?api_key=\(key)&language=fr-FR&region=FR&watch_region=FR&with_watch_providers=\(providers)&with_genres=10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc"
                    : "https://api.themoviedb.org/3/discover/tv?api_key=\(key)&language=fr-FR&watch_region=FR&with_watch_providers=\(providers)&with_genres=16,10762&sort_by=popularity.desc")
                : "https://api.themoviedb.org/3/discover/\(ep)?api_key=\(key)&language=fr-FR&region=FR&watch_region=FR&with_watch_providers=\(providers)&with_watch_monetization_types=flatrate|free|ads&sort_by=popularity.desc&vote_count.gte=40"
            let ratedUrl: String = kidsMode
                ? (isMovie
                    ? "https://api.themoviedb.org/3/discover/movie?api_key=\(key)&language=fr-FR&region=FR&with_genres=10751&certification_country=FR&certification.lte=U&sort_by=vote_average.desc&vote_count.gte=150"
                    : "https://api.themoviedb.org/3/discover/tv?api_key=\(key)&language=fr-FR&with_genres=10762&sort_by=vote_average.desc&vote_count.gte=80")
                : "https://api.themoviedb.org/3/discover/\(ep)?api_key=\(key)&language=fr-FR&region=FR&watch_region=FR&with_watch_providers=\(providers)&with_watch_monetization_types=flatrate|free|ads&sort_by=vote_average.desc&vote_count.gte=300"

            async let d1: TMDBListResponse? = try? fetch(trendUrl)
            async let d2: TMDBListResponse? = try? fetch(frAllUrl)
            async let d3: TMDBListResponse? = try? fetch(ratedUrl)
            addRanked((await d1?.results ?? []).map { $0.toMetaPreview(type: type) }, weight: 2.6)
            addRanked((await d2?.results ?? []).map { $0.toMetaPreview(type: type) }, weight: 2.1)
            addRanked((await d3?.results ?? []).map { $0.toMetaPreview(type: type) }, weight: 0.9)
        }

        if scoreMap.count < 10 {
            async let p1: CatalogResponse? = try? fetch("\(Self.publicTmdbAddonBase)/catalog/\(type)/tmdb.trending.json")
            async let p2: CatalogResponse? = try? fetch("\(Self.publicTmdbAddonBase)/catalog/\(type)/tmdb.popular.json")
            async let p3: CatalogResponse? = try? fetch("\(Self.publicTmdbAddonBase)/catalog/\(type)/tmdb.top.json")
            addRanked(await p1?.metas ?? [], weight: 2.6)
            addRanked(await p2?.metas ?? [], weight: 2.0)
            addRanked(await p3?.metas ?? [], weight: 0.8)
        }

        let sorted = order.compactMap { scoreMap[$0] }.sorted { $0.1 > $1.1 }.map(\.0)
        var seenNames = Set<String>()
        var finalOut: [MetaPreview] = []
        for item in sorted {
            let norm = item.name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if !norm.isEmpty && seenNames.insert(norm).inserted {
                finalOut.append(item)
                if finalOut.count >= 10 { break }
            }
        }
        return finalOut
    }

    func fetchHeroReleases(apiKey: String?, kidsMode: Bool = false) async -> [HeroSlide] {
        var slides: [HeroSlide] = []
        var seen = Set<String>()
        func appendIfNew(_ s: HeroSlide) {
            guard s.item.poster != nil || s.item.background != nil else { return }
            if kidsMode && !Self.isAllowedInKidsMode(s.item) { return }
            guard !seen.contains(s.id) else { return }
            seen.insert(s.id)
            slides.append(s)
        }

        if let rawKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !rawKey.isEmpty {
            let mUrl = kidsMode
                ? "https://api.themoviedb.org/3/discover/movie?api_key=\(rawKey)&language=fr-FR&with_genres=16,10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc"
                : "https://api.themoviedb.org/3/trending/movie/week?api_key=\(rawKey)&language=fr-FR"
            let nowUrl = kidsMode
                ? "https://api.themoviedb.org/3/discover/movie?api_key=\(rawKey)&language=fr-FR&with_genres=10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc&page=2"
                : "https://api.themoviedb.org/3/movie/now_playing?api_key=\(rawKey)&language=fr-FR&region=FR"
            let tvUrl = kidsMode
                ? "https://api.themoviedb.org/3/discover/tv?api_key=\(rawKey)&language=fr-FR&with_genres=16,10762&sort_by=popularity.desc"
                : "https://api.themoviedb.org/3/trending/tv/week?api_key=\(rawKey)&language=fr-FR"
            let airUrl = kidsMode
                ? "https://api.themoviedb.org/3/discover/tv?api_key=\(rawKey)&language=fr-FR&with_genres=10762&sort_by=popularity.desc&page=2"
                : "https://api.themoviedb.org/3/tv/on_the_air?api_key=\(rawKey)&language=fr-FR"

            async let trMov: TMDBListResponse? = try? fetch(mUrl)
            async let nowMov: TMDBListResponse? = try? fetch(nowUrl)
            async let trTv: TMDBListResponse? = try? fetch(tvUrl)
            async let airTv: TMDBListResponse? = try? fetch(airUrl)

            let a = (await trMov?.results ?? []).map { HeroSlide(item: $0.toMetaPreview(type: "movie"), badge: kidsMode ? "Jeunesse • Film" : "Tendance • Streaming & Ciné") }
            let b = (await trTv?.results ?? []).map { HeroSlide(item: $0.toMetaPreview(type: "series"), badge: kidsMode ? "Jeunesse • Série" : "Série tendance • Streaming") }
            let c = (await nowMov?.results ?? []).map { HeroSlide(item: $0.toMetaPreview(type: "movie"), badge: kidsMode ? "Famille • Animation" : "Sortie cinéma") }
            let d = (await airTv?.results ?? []).map { HeroSlide(item: $0.toMetaPreview(type: "series"), badge: kidsMode ? "Dessin animé" : "Nouveauté • Plateformes") }

            for i in 0..<4 {
                if i < a.count { appendIfNew(a[i]) }
                if i < b.count { appendIfNew(b[i]) }
                if i < c.count { appendIfNew(c[i]) }
                if i < d.count { appendIfNew(d[i]) }
                if slides.count >= 8 { break }
            }
        }

        // Repli / mode sans clé TMDB : tendances TMDB FR publiques (`tmdb.elfhosted.com` fr-FR)
        if slides.count < 6 {
            async let pubMov: CatalogResponse? = try? fetch("\(Self.publicTmdbAddonBase)/catalog/movie/tmdb.trending.json")
            async let pubTv: CatalogResponse? = try? fetch("\(Self.publicTmdbAddonBase)/catalog/series/tmdb.trending.json")
            let mList = (await pubMov?.metas ?? []).map { HeroSlide(item: $0, badge: "Tendance • Streaming & Ciné") }
            let tList = (await pubTv?.metas ?? []).map { HeroSlide(item: $0, badge: "Série tendance • Streaming") }
            for i in 0..<5 {
                if i < mList.count { appendIfNew(mList[i]) }
                if i < tList.count { appendIfNew(tList[i]) }
                if slides.count >= 8 { break }
            }
        }

        let top = Array(slides.prefix(8))
        return await withTaskGroup(of: (Int, HeroSlide).self) { group in
            for (idx, slide) in top.enumerated() {
                group.addTask {
                    let logo = await self.fetchOfficialLogo(for: slide.item, apiKey: apiKey)
                    var updated = slide.item
                    if let logo, !logo.isEmpty { updated.logo = logo }
                    return (idx, HeroSlide(item: updated, badge: slide.badge))
                }
            }
            var out: [(Int, HeroSlide)] = []
            for await pair in group { out.append(pair) }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    // MARK: - Découverte aléatoire mondiale hors bulle (« Au hasard » — Cinemeta + TMDB profond)
    func fetchRandomDiscovery(type: String, apiKey: String?) async -> [MetaPreview] {
        let genres = [
            "Action", "Adventure", "Animation", "Biography", "Comedy", "Crime",
            "Documentary", "Drama", "Family", "Fantasy", "History", "Horror",
            "Mystery", "Romance", "Sci-Fi", "Thriller", "War", "Western"
        ]
        let chosenGenre = genres.randomElement() ?? "Drama"
        let encodedGenre = chosenGenre.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? chosenGenre
        let skipGenre = Int.random(in: 0...13) * 20
        let skipRated = Int.random(in: 0...23) * 20

        let genreURL = "https://v3-cinemeta.strem.io/catalog/\(type)/top/genre=\(encodedGenre)&skip=\(skipGenre).json"
        let ratedURL = "https://v3-cinemeta.strem.io/catalog/\(type)/imdbRating/skip=\(skipRated).json"

        async let genreResp: CatalogResponse? = try? fetch(genreURL)
        async let ratedResp: CatalogResponse? = try? fetch(ratedURL)
        async let tmdbResp: [MetaPreview] = fetchRandomTMDB(type: type, apiKey: apiKey)

        var pool: [MetaPreview] = []
        if let metas = await genreResp?.metas {
            pool.append(contentsOf: metas.filter { $0.poster != nil || $0.background != nil })
        }
        if let metas = await ratedResp?.metas {
            pool.append(contentsOf: metas.filter { $0.poster != nil || $0.background != nil })
        }
        pool.append(contentsOf: await tmdbResp)
        return pool
    }

    func fetchRandomTMDB(type: String, apiKey: String?) async -> [MetaPreview] {
        guard let rawKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !rawKey.isEmpty else {
            return []
        }
        let endpoint = type == "movie" ? "movie" : "tv"
        let genreIds = type == "movie"
            ? [28, 12, 16, 35, 80, 99, 18, 10751, 14, 36, 27, 10402, 9648, 10749, 878, 53, 10752, 37]
            : [10759, 16, 35, 80, 99, 18, 10751, 9648, 10765, 10768, 37]
        let gId = genreIds.randomElement() ?? 18
        let sorts = ["vote_average.desc", "vote_count.desc", "popularity.desc"]
        let sortBy = sorts.randomElement() ?? "vote_average.desc"
        let page = Int.random(in: 1...45)
        let minYear = Int.random(in: 1975...2020)
        let dateParam = type == "movie" ? "primary_release_date.gte=\(minYear)-01-01" : "first_air_date.gte=\(minYear)-01-01"
        let url = "https://api.themoviedb.org/3/discover/\(endpoint)?api_key=\(rawKey)&language=fr-FR&with_genres=\(gId)&sort_by=\(sortBy)&vote_count.gte=30&\(dateParam)&page=\(page)"
        guard let resp: TMDBListResponse = try? await fetch(url) else { return [] }
        return (resp.results ?? []).map { $0.toMetaPreview(type: type) }
    }

    static func toCinemetaEnglishGenre(_ g: String) -> String {
        let k = g.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).trimmingCharacters(in: .whitespacesAndNewlines)
        if k.isEmpty { return "" }
        if k.contains("science") || k == "sf" || k.contains("sci-fi") || k.contains("scifi") { return "Sci-Fi" }
        if k.contains("policier") || k.contains("crime") || k.contains("polar") { return "Crime" }
        if k.contains("horreur") || k.contains("epouvante") || k.contains("horror") { return "Horror" }
        if k.contains("fantastique") || k.contains("fantasy") { return "Fantasy" }
        if k.contains("comedie") || k.contains("comedy") { return "Comedy" }
        if k.contains("animation") || k.contains("anime") || k.contains("dessin") { return "Animation" }
        if k.contains("romance") || k.contains("amour") { return "Romance" }
        if k.contains("thriller") || k.contains("suspense") { return "Thriller" }
        if k.contains("mystere") || k.contains("mystery") { return "Mystery" }
        if k.contains("aventure") || k.contains("adventure") { return "Adventure" }
        if k.contains("action") { return "Action" }
        if k.contains("famille") || k.contains("family") || k.contains("jeunesse") { return "Family" }
        if k.contains("guerre") || k.contains("war") { return "War" }
        if k.contains("histoire") || k.contains("historique") || k.contains("history") { return "History" }
        if k.contains("western") { return "Western" }
        if k.contains("documentaire") || k.contains("documentary") { return "Documentary" }
        if k.contains("musique") || k.contains("music") { return "Music" }
        if k.contains("drame") || k.contains("drama") || k.contains("kdrama") { return "Drama" }
        return ""
    }

    private static func detectCoherenceFlags(_ item: MetaPreview) -> (isAnim: Bool, isKorean: Bool, genresEn: Set<String>) {
        let genresEn = Set((item.genres ?? []).map(toCinemetaEnglishGenre).filter { !$0.isEmpty })
        let blob = "\(item.name) \(item.description ?? "") \((item.genres ?? []).joined(separator: " "))"
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        let isAnim = genresEn.contains("Animation") || blob.range(of: #"\b(anime|animation|dessin anime|shonen|seinen)\b"#, options: .regularExpression) != nil
        let isKor = blob.range(of: #"\b(korea|coree|coreen|seoul|kdrama|k-drama|joseon|chaebol)\b"#, options: .regularExpression) != nil
        return (isAnim, isKor, genresEn)
    }

    private func parseTmdbListWithMeta(_ txt: String?, type: String) -> [(MetaPreview, Set<Int>, String)] {
        guard let txt, let data = txt.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["results"] as? [[String: Any]] else { return [] }
        return arr.compactMap { o in
            guard let id = o["id"] as? Int, id > 0 else { return nil }
            let name = ((type == "movie" ? o["title"] : o["name"]) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let gids = Set((o["genre_ids"] as? [Int]) ?? [])
            let lang = (o["original_language"] as? String)?.lowercased() ?? ""
            let poster = (o["poster_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w500\($0)" }
            let bg = (o["backdrop_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w1280\($0)" }
            let rel = (type == "movie" ? o["release_date"] : o["first_air_date"]) as? String ?? ""
            let yr = rel.count >= 4 ? String(rel.prefix(4)) : nil
            let vote = o["vote_average"] as? Double ?? 0
            let preview = MetaPreview(
                id: "tmdb:\(id)", type: type, name: name, poster: poster, background: bg,
                description: (o["overview"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                releaseInfo: yr, imdbRating: vote > 0 ? String(format: "%.1f", vote) : nil, genres: nil
            )
            return (preview, gids, lang)
        }
    }

    /// Recommandations 100 % cohérentes en français pour un film ou une série :
    /// Saga/Collection TMDB + `/recommendations` + `/discover` (langue & genres exacts) + `/similar` filtré strictement + repli Cinemeta anglais cohérent (zéro trending hors-sujet !).
    func fetchRecommendations(for item: MetaPreview, apiKey: String?, canonicalId: String? = nil) async -> [MetaPreview] {
        let isMovie = (item.type == "movie")
        let endpoint = isMovie ? "movie" : "tv"
        let mediaType = isMovie ? "movie" : "series"
        var results: [MetaPreview] = []

        func normTitle(_ raw: String) -> String {
            let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        }

        let seedNorm = normTitle(item.name)
        let seedYear = Int(String((item.releaseInfo ?? "").prefix(4))) ?? 0
        let flags = Self.detectCoherenceFlags(item)
        var seedIsAnim = flags.isAnim
        var seedIsKorean = flags.isKorean
        let seedGenresEn = flags.genresEn
        var seedLang = ""
        var seedGenreIds = Set<Int>()
        var seenKeys = Set<String>([item.uniqueKey])
        var seenTitles = Set<String>(seedNorm.isEmpty ? [] : [seedNorm])

        func appendUnique(_ m: MetaPreview, strict: Bool = false, mGenreIds: Set<Int> = [], mLang: String = "") {
            guard m.poster != nil || m.background != nil else { return }
            guard !Self.isPoisonedAddonTitle(m.name) else { return }
            let nt = normTitle(m.name)
            if !nt.isEmpty && seenTitles.contains(nt) { return }
            guard !seenKeys.contains(m.uniqueKey) else { return }
            if strict {
                let mf = Self.detectCoherenceFlags(m)
                let candAnim = mf.isAnim || mGenreIds.contains(16)
                if seedIsAnim != candAnim { return }
                if (seedIsKorean || seedLang == "ko") && !mf.isKorean && !mLang.isEmpty && mLang != "ko" && mLang != "ja" {
                    let specOv = seedGenresEn.filter { $0 != "Drama" && mf.genresEn.contains($0) }.count
                    if specOv < 2 { return }
                }
                if !seedGenreIds.isEmpty && !mGenreIds.isEmpty {
                    let ov = mGenreIds.intersection(seedGenreIds)
                    if ov.isEmpty { return }
                    if seedGenreIds.count >= 2 && ov.count == 1 && ov.contains(18) { return }
                } else if !seedGenresEn.isEmpty && !mf.genresEn.isEmpty {
                    let ov = mf.genresEn.intersection(seedGenresEn)
                    if ov.isEmpty { return }
                    if seedGenresEn.count >= 2 && ov.count == 1 && ov.contains("Drama") { return }
                }
            }
            if !nt.isEmpty { seenTitles.insert(nt) }
            seenKeys.insert(m.uniqueKey)
            results.append(m)
        }

        if let rawKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !rawKey.isEmpty {
            let lookupId = canonicalId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? canonicalId! : item.id
            var tmdbId: Int? = nil
            if item.id.lowercased().hasPrefix("tmdb:") {
                tmdbId = Int(item.id.dropFirst(5).split(separator: ":").first ?? "")
            } else if lookupId.lowercased().hasPrefix("tmdb:") {
                tmdbId = Int(lookupId.dropFirst(5).split(separator: ":").first ?? "")
            } else if lookupId.hasPrefix("tt") || item.id.hasPrefix("tt") {
                let imdb = lookupId.hasPrefix("tt") ? lookupId : item.id
                let findURL = "https://api.themoviedb.org/3/find/\(imdb)?api_key=\(rawKey)&external_source=imdb_id&language=fr-FR"
                if let findResp: TMDBFindResponse = try? await fetch(findURL) {
                    tmdbId = isMovie ? findResp.movie_results?.first?.id : findResp.tv_results?.first?.id
                }
            }
            if tmdbId == nil && !item.name.isEmpty,
               let q = item.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let sTxt = await fetchRawString("https://api.themoviedb.org/3/search/\(endpoint)?api_key=\(rawKey)&language=fr-FR&query=\(q)&page=1"),
               let sData = sTxt.data(using: .utf8),
               let sRoot = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
               let sArr = sRoot["results"] as? [[String: Any]] {
                let best = sArr.prefix(5).first(where: { o in
                    let rel = (isMovie ? o["release_date"] : o["first_air_date"]) as? String ?? ""
                    let ry = Int(String(rel.prefix(4))) ?? 0
                    return seedYear > 0 && ry > 0 && abs(ry - seedYear) <= 1
                }) ?? sArr.first
                tmdbId = best?["id"] as? Int
            }
            if let tid = tmdbId {
                var collId: Int? = nil
                var kwIds: [Int] = []
                if let detTxt = await fetchRawString("https://api.themoviedb.org/3/\(endpoint)/\(tid)?api_key=\(rawKey)&language=fr-FR&append_to_response=keywords"),
                   let detData = detTxt.data(using: .utf8),
                   let detObj = try? JSONSerialization.jsonObject(with: detData) as? [String: Any] {
                    if let ol = (detObj["original_language"] as? String)?.lowercased(), !ol.isEmpty { seedLang = ol }
                    if seedLang == "ko" { seedIsKorean = true }
                    for g in (detObj["genres"] as? [[String: Any]]) ?? [] {
                        if let gid = g["id"] as? Int, gid > 0 { seedGenreIds.insert(gid) }
                    }
                    if seedGenreIds.contains(16) { seedIsAnim = true }
                    if let c = detObj["belongs_to_collection"] as? [String: Any], let cid = c["id"] as? Int, cid > 0 { collId = cid }
                    if let kwObj = detObj["keywords"] as? [String: Any] {
                        let kwArr = (kwObj["keywords"] as? [[String: Any]]) ?? (kwObj["results"] as? [[String: Any]]) ?? []
                        kwIds = kwArr.prefix(4).compactMap { $0["id"] as? Int }
                    }
                }
                let finalCollId = collId
                let finalSeedIsAnim = seedIsAnim
                let finalSeedLang = seedLang
                let finalKwIds = kwIds
                let specGids = seedGenreIds.filter { $0 != 18 }.prefix(2)
                let discGids = specGids.isEmpty ? Array(seedGenreIds.prefix(2)) : Array(specGids)

                async let sagaParts: [MetaPreview] = {
                    guard isMovie, let cid = finalCollId,
                          let collTxt = await fetchRawString("https://api.themoviedb.org/3/collection/\(cid)?api_key=\(rawKey)&language=fr-FR"),
                          let collData = collTxt.data(using: .utf8),
                          let collObj = try? JSONSerialization.jsonObject(with: collData) as? [String: Any],
                          let parts = collObj["parts"] as? [[String: Any]] else { return [] }
                    var out: [MetaPreview] = []
                    for p in parts {
                        guard let pid = p["id"] as? Int, pid > 0, pid != tid else { continue }
                        let title = (p["title"] as? String)?.isEmpty == false ? (p["title"] as! String) : (p["original_title"] as? String ?? "")
                        guard !title.isEmpty else { continue }
                        let poster = (p["poster_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w500\($0)" }
                        let bg = (p["backdrop_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w1280\($0)" }
                        let rel = (p["release_date"] as? String).map { String($0.prefix(4)) }
                        let vote = p["vote_average"] as? Double ?? 0
                        out.append(MetaPreview(
                            id: "tmdb:\(pid)", type: "movie", name: title, poster: poster, background: bg,
                            description: p["overview"] as? String, releaseInfo: rel,
                            imdbRating: vote > 0 ? String(format: "%.1f", vote) : nil, genres: item.genres
                        ))
                    }
                    return out
                }()
                async let recRaw: String? = fetchRawString("https://api.themoviedb.org/3/\(endpoint)/\(tid)/recommendations?api_key=\(rawKey)&language=fr-FR&page=1")
                async let discRaw: String? = {
                    guard !discGids.isEmpty else { return nil }
                    var u = "https://api.themoviedb.org/3/discover/\(endpoint)?api_key=\(rawKey)&language=fr-FR&include_adult=false&sort_by=vote_count.desc&vote_average.gte=6.2&with_genres=\(discGids.map(String.init).joined(separator: ","))"
                    if !finalSeedIsAnim { u += "&without_genres=16" }
                    if ["ko","ja","fr","es","tr","hi","it"].contains(finalSeedLang) { u += "&with_original_language=\(finalSeedLang)" }
                    else if !finalKwIds.isEmpty, let ke = finalKwIds.map(String.init).joined(separator: "|").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) { u += "&with_keywords=\(ke)" }
                    return await fetchRawString(u)
                }()
                async let simRaw: String? = fetchRawString("https://api.themoviedb.org/3/\(endpoint)/\(tid)/similar?api_key=\(rawKey)&language=fr-FR&page=1")

                for preview in await sagaParts { appendUnique(preview); if results.count >= 18 { break } }
                for (m, gids, lang) in parseTmdbListWithMeta(await recRaw, type: mediaType) {
                    if seedIsAnim == gids.contains(16) { appendUnique(m, strict: false, mGenreIds: gids, mLang: lang) }
                    if results.count >= 18 { break }
                }
                for (m, gids, lang) in parseTmdbListWithMeta(await discRaw, type: mediaType) {
                    appendUnique(m, strict: true, mGenreIds: gids, mLang: lang)
                    if results.count >= 18 { break }
                }
                if results.count < 14 {
                    for (m, gids, lang) in parseTmdbListWithMeta(await simRaw, type: mediaType) {
                        appendUnique(m, strict: true, mGenreIds: gids, mLang: lang)
                        if results.count >= 18 { break }
                    }
                }
            }
        }

        // Repli 100 % cohérent SANS clé TMDB (JAMAIS de tmdb.trending.json hors-sujet, JAMAIS de genre français envoyé à Cinemeta !)
        if results.count < 10 {
            if seedIsKorean || seedLang == "ko" {
                let kPool = await CinephileAssistant.fetchDeepRandomPool(type: mediaType, styleKey: "kdrama", apiKey: nil)
                for m in kPool { appendUnique(m); if results.count >= 16 { break } }
            }
            let specificCm = seedGenresEn.filter { $0 != "Drama" }
            let queryGenre = seedIsAnim ? "Animation" : (specificCm.first ?? seedGenresEn.first ?? "")
            if results.count < 12 && !queryGenre.isEmpty && !(seedIsKorean && results.count >= 6),
               let encGenre = queryGenre.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
               let cinGenre: CatalogResponse = try? await fetch("https://v3-cinemeta.strem.io/catalog/\(mediaType)/top/genre=\(encGenre).json") {
                var scored: [(MetaPreview, Double)] = []
                for m in (cinGenre.metas ?? []) {
                    let mf = Self.detectCoherenceFlags(m)
                    if seedIsAnim != mf.isAnim { continue }
                    let ov = seedGenresEn.intersection(mf.genresEn)
                    if seedGenresEn.count >= 2 && ov.count < 2 && !(ov.count == 1 && !ov.contains("Drama")) { continue }
                    let specCount = ov.filter { $0 != "Drama" }.count
                    let ratingVal = Double(m.imdbRating ?? "") ?? 0.0
                    let sc = Double(ov.count) * 10.0 + Double(specCount) * 8.0 + ratingVal * 0.15
                    scored.append((m, sc))
                }
                scored.sort { $0.1 > $1.1 }
                for (m, _) in scored {
                    appendUnique(m)
                    if results.count >= 18 { break }
                }
            }
        }
        return results
    }

    static func releaseYear(from str: String?) -> Int {
        guard let str else { return 0 }
        let digits = str.prefix(4)
        if digits.count == 4, let y = Int(digits) { return y }
        return 0
    }

    static func translateCatalogTitle(_ raw: String, type: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let exact: [String: String] = [
            "popular": type == "series" ? "Séries populaires" : "Films populaires",
            "top": type == "series" ? "Séries les mieux notées" : "Films les mieux notés",
            "featured": type == "series" ? "Séries à la une" : "Films à la une",
            "trending": type == "series" ? "Séries tendances" : "Films tendances",
            "new": type == "series" ? "Nouvelles séries" : "Nouveaux films",
            "popular - movies": "Films populaires",
            "popular - series": "Séries populaires",
            "top - movies": "Films les mieux notés",
            "top - series": "Séries les mieux notées"
        ]
        if let hit = exact[lower] { return hit }
        var out = raw
        let replacements: [(String, String)] = [
            ("Popular", "Populaires"),
            ("Trending", "Tendances"),
            ("Featured", "À la une"),
            ("Top Rated", "Mieux notés"),
            ("Movies", "Films"),
            ("Movie", "Film"),
            ("Series", "Séries")
        ]
        for (en, fr) in replacements {
            out = out.replacingOccurrences(of: en, with: fr)
        }
        return out
    }

    static func translateGenres(_ genres: [String]?) -> [String]? {
        guard let genres else { return nil }
        let map: [String: String] = [
            "Adventure": "Aventure",
            "Action & Adventure": "Action & Aventure",
            "Biography": "Biographie",
            "Comedy": "Comédie",
            "Crime": "Policier",
            "Documentary": "Documentaire",
            "Drama": "Drame",
            "Family": "Familial",
            "Fantasy": "Fantastique",
            "History": "Histoire",
            "Horror": "Horreur",
            "Kids": "Enfants",
            "Music": "Musique",
            "Mystery": "Mystère",
            "News": "Actualités",
            "Reality": "Téléréalité",
            "Reality-TV": "Téléréalité",
            "Sci-Fi": "Science-Fiction",
            "Science Fiction": "Science-Fiction",
            "Sci-Fi & Fantasy": "Science-Fiction & Fantastique",
            "War": "Guerre",
            "War & Politics": "Guerre & Politique"
        ]
        return genres.map { map[$0] ?? $0 }
    }

    static func inferOriginalLanguage(raw: String?, country: String?, language: String?, id: String) -> String? {
        if let r = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           (2...3).contains(r.count), r != "und" {
            return (r == "ara" || r == "arb") ? "ar" : r
        }
        let lid = id.lowercased()
        if lid.hasPrefix("kitsu:") || lid.hasPrefix("mal:") { return "ja" }
        let c = (country ?? "").lowercased()
        let l = (language ?? "").lowercased()
        let combined = "\(l) \(c)"
        if combined.contains("arabic") || combined.contains("arabe") || combined.contains("egypt") || combined.contains("égypte")
            || combined.contains("leban") || combined.contains("liban") || combined.contains("syria") || combined.contains("syrie")
            || combined.contains("moroc") || combined.contains("maroc") || combined.contains("tunis") || combined.contains("alger")
            || combined.contains("algér") || combined.contains("saudi") || combined.contains("arabie") || combined.contains("emirat")
            || combined.contains("émirat") || combined.contains("kuwait") || combined.contains("koweït") || combined.contains("jordan")
            || combined.contains("qatar") || combined.contains("iraq") || combined.contains("irak") || combined.contains("palestin")
            || ["eg", "lb", "sy", "ma", "tn", "dz", "sa", "ae", "kw", "jo", "qa", "iq", "ps", "om", "bh", "ye", "ly", "sd"].contains(c) {
            return "ar"
        }
        if combined.contains("japan") || combined.contains("japon") || c == "jp" { return "ja" }
        if combined.contains("korea") || combined.contains("corée") || combined.contains("coree") || c == "kr" { return "ko" }
        if combined.contains("china") || combined.contains("chine") || combined.contains("mandarin") || combined.contains("cantonese") || combined.contains("taiwan") || combined.contains("hong kong") || ["cn", "tw", "hk"].contains(c) { return "zh" }
        if combined.contains("spain") || combined.contains("espagne") || combined.contains("spanish") || combined.contains("mexico") || combined.contains("mexique") || ["es", "mx", "co"].contains(c) { return "es" }
        if combined.contains("german") || combined.contains("allemagne") || ["de", "at"].contains(c) { return "de" }
        if combined.contains("ital") || c == "it" { return "it" }
        if combined.contains("turkey") || combined.contains("turquie") || combined.contains("turkish") || c == "tr" { return "tr" }
        if combined.contains("india") || combined.contains("inde") || combined.contains("hindi") || c == "in" { return "hi" }
        if combined.contains("brazil") || combined.contains("brésil") || combined.contains("portug") || ["br", "pt"].contains(c) { return "pt" }
        if combined.contains("russia") || combined.contains("russie") || c == "ru" { return "ru" }
        if combined.contains("thailand") || combined.contains("thaïland") || c == "th" { return "th" }
        if combined.contains("sweden") || combined.contains("suède") || c == "se" { return "sv" }
        if combined.contains("denmark") || combined.contains("danemark") || c == "dk" { return "da" }
        if combined.contains("norway") || combined.contains("norvège") || c == "no" { return "no" }
        if combined.contains("poland") || combined.contains("pologne") || c == "pl" { return "pl" }
        if combined.contains("netherlands") || combined.contains("pays-bas") || combined.contains("dutch") || c == "nl" { return "nl" }
        if combined.contains("france") || combined.contains("french") || combined.contains("français") || c == "fr" { return "fr" }
        if combined.contains("united states") || combined.contains("usa") || combined.contains("united kingdom") || combined.contains("uk") || combined.contains("english") || ["us", "gb", "au", "nz", "ie"].contains(c) { return "en" }
        return nil
    }

    static func originalLanguageLabel(_ iso: String?) -> String {
        switch iso?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "ja", "jpn": return "japonaise"
        case "ko", "kor": return "coréenne"
        case "en", "eng": return "anglaise"
        case "es", "spa": return "espagnole"
        case "de", "deu", "ger": return "allemande"
        case "it", "ita": return "italienne"
        case "zh", "zho", "chi": return "chinoise"
        case "fr", "fre", "fra": return "française"
        case "pt", "por": return "portugaise"
        case "tr", "tur": return "turque"
        case "hi", "hin": return "hindi"
        case "ru", "rus": return "russe"
        case "th", "tha": return "thaïlandaise"
        case "sv", "swe": return "suédoise"
        case "da", "dan": return "danoise"
        case "no", "nor": return "norvégienne"
        case "pl", "pol": return "polonaise"
        case "nl", "nld", "dut": return "néerlandaise"
        case "ar", "ara": return "arabe"
        default: return "originale"
        }
    }

    struct StreamLanguageSelection {
        let streamIndex: Int
        let hasVf: Bool
        let hasVostfr: Bool
        let matchedRequested: Bool
        let unavailableMessage: String?
    }

    private static func streamBlob(_ s: StremioStream) -> String {
        "\(s.name ?? "") \(s.title ?? "") \(s.description ?? "") \(s.behaviorHints?.filename ?? "")".lowercased()
    }

    private static func hasRegexWord(_ b: String, _ pattern: String) -> Bool {
        b.range(of: pattern, options: .regularExpression) != nil
    }

    private static func streamMatchesCountryTag(_ b: String, iso: String?) -> Bool {
        guard let c = iso?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !c.isEmpty else { return false }
        switch c {
        case "ja", "jpn": return hasRegexWord(b, "\\b(jap|jpn|japanese|japonais|japon)\\b") || b.contains("🇯🇵")
        case "ko", "kor": return hasRegexWord(b, "\\b(kor|korean|coréen|coreen|kr)\\b") || b.contains("🇰🇷")
        case "en", "eng": return hasRegexWord(b, "\\b(eng|english|anglais|us|uk)\\b") || b.contains("🇺🇸") || b.contains("🇬🇧")
        case "es", "spa": return hasRegexWord(b, "\\b(spa|esp|spanish|espagnol|castellano|latino)\\b") || b.contains("🇪🇸") || b.contains("🇲🇽")
        case "de", "deu", "ger": return hasRegexWord(b, "\\b(ger|deu|german|allemand)\\b") || b.contains("🇩🇪")
        case "it", "ita": return hasRegexWord(b, "\\b(ita|italian|italien)\\b") || b.contains("🇮🇹")
        case "zh", "zho", "chi": return hasRegexWord(b, "\\b(chi|zho|chinese|chinois|mandarin|cantonese)\\b") || b.contains("🇨🇳") || b.contains("🇹🇼")
        case "pt", "por": return hasRegexWord(b, "\\b(por|pt-br|portuguese|portugais|dublado)\\b") || b.contains("🇧🇷") || b.contains("🇵🇹")
        case "tr", "tur": return hasRegexWord(b, "\\b(tur|turkish|turc)\\b") || b.contains("🇹🇷")
        case "hi", "hin": return hasRegexWord(b, "\\b(hin|hindi)\\b") || b.contains("🇮🇳")
        case "ru", "rus": return hasRegexWord(b, "\\b(rus|russian|russe)\\b") || b.contains("🇷🇺")
        case "th", "tha": return hasRegexWord(b, "\\b(tha|thai|thaï)\\b") || b.contains("🇹🇭")
        case "sv", "swe": return hasRegexWord(b, "\\b(swe|swedish|suédois)\\b") || b.contains("🇸🇪")
        case "da", "dan": return hasRegexWord(b, "\\b(dan|danish|danois)\\b") || b.contains("🇩🇰")
        case "no", "nor": return hasRegexWord(b, "\\b(nor|norwegian|norvégien)\\b") || b.contains("🇳🇴")
        case "pl", "pol": return hasRegexWord(b, "\\b(pol|polish|polonais)\\b") || b.contains("🇵🇱")
        case "nl", "nld", "dut": return hasRegexWord(b, "\\b(dut|nld|dutch|néerlandais)\\b") || b.contains("🇳🇱")
        case "ar", "ara", "arb":
            return hasRegexWord(b, #"\b(ar|ara|arb|arab|arabic|arabe|egypt|egyptian|shahid|mbc|osn|watchit|ramadan)\b|[\u0600-\u06FF]"#)
                || b.contains("🇸🇦") || b.contains("🇪🇬") || b.contains("🇱🇧") || b.contains("🇲🇦") || b.contains("🇹🇳") || b.contains("🇩🇿") || b.contains("🇦🇪") || b.contains("🇸🇾")
        case "fr", "fre", "fra": return hasRegexWord(b, "\\b(vff|vfq|vfi|vf2|vf|truefrench|french|fre|fra|français|francais)\\b") || b.contains("🇫🇷")
        default: return hasRegexWord(b, "\\b\(NSRegularExpression.escapedPattern(for: c))\\b")
        }
    }

    private static func streamHasOtherForeignDubOnly(_ b: String, origIso: String?) -> Bool {
        if b.contains("multi") || b.contains("dual") || b.contains("vostfr") || b.contains("subfr") || b.contains("subfrench") {
            return false
        }
        let orig = origIso?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let orig, streamMatchesCountryTag(b, iso: orig) { return false }
        let otherIsos = ["de", "es", "it", "ru", "pt", "pl", "tr", "hi", "zh", "ja", "ko", "ar", "en"].filter { $0 != orig }
        return otherIsos.contains { iso in
            if iso == "en" {
                return (orig != nil && orig != "en") && hasRegexWord(b, "\\b(eng|english|dub|dubbed)\\b")
            }
            if iso == "ar" {
                return (orig != nil && orig != "ar") && hasRegexWord(b, "\\b(arabic|arabe)\\b")
            }
            return streamMatchesCountryTag(b, iso: iso)
        }
    }

    private static func normalizeTitleForEpMatch(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "" }
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        return folded
            .replacingOccurrences(of: "['’`._\\-:/\\\\|()\\[\\]]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isFrenchOriginalIso(_ iso: String?) -> Bool {
        guard let c = iso?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !c.isEmpty else { return false }
        return c == "fr" || c == "fre" || c == "fra" || c.hasPrefix("fr-")
    }

    private static func extractStreamFileLine(_ s: StremioStream) -> String {
        if let bh = s.behaviorHints?.filename?.trimmingCharacters(in: .whitespacesAndNewlines), !bh.isEmpty {
            return bh
        }
        let raw = (s.description ?? s.title ?? s.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty {
            let lines = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if let mediaLine = lines.first(where: {
                $0.range(of: "\\.(mkv|mp4|avi|m4v|mov|ts|webm)\\b", options: [.regularExpression, .caseInsensitive]) != nil ||
                $0.contains("📁") ||
                $0.range(of: "livre\\s+[ivx1-9]|s\\d{1,2}e\\d{1,3}", options: [.regularExpression, .caseInsensitive]) != nil
            }) {
                return mediaLine
            }
            let fallback = lines.count >= 2 ? lines[1] : (lines.first ?? "")
            if !fallback.isEmpty { return fallback }
        }
        if let u = s.url, let parsed = URL(string: u) {
            return parsed.lastPathComponent.removingPercentEncoding ?? parsed.lastPathComponent
        }
        return ""
    }

    private static func firstRegexCaptures(_ pattern: String, in text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let m = re.firstMatch(in: text, options: [], range: range) else { return nil }
        var out: [String] = []
        for i in 1..<m.numberOfRanges {
            let r = m.range(at: i)
            out.append(r.location != NSNotFound ? ns.substring(with: r) : "")
        }
        return out
    }

    private static func parseRomanOrArabicLivre(_ text: String) -> Int? {
        let cleaned = text
            .replacingOccurrences(of: "livres?\\s+[ivx1-9]+\\s*(?:[àa]|-|–)\\s*[ivx1-9]+", with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "saisons?\\s+\\d+\\s*(?:[àa]|-|–)\\s*\\d+", with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "seasons?\\s+\\d+\\s*(?:to|-|–)\\s*\\d+", with: " ", options: [.regularExpression, .caseInsensitive])
        guard let caps = firstRegexCaptures("\\b(?:livre|book|saison|season)[\\s._-]*(vi|iv|iii|ii|v|i|10|\\d)\\b", in: cleaned),
              let tok = caps.first?.uppercased() else { return nil }
        switch tok {
        case "I": return 1
        case "II": return 2
        case "III": return 3
        case "IV": return 4
        case "V": return 5
        case "VI": return 6
        default: return Int(tok)
        }
    }

    static func scoreStreamEpisodeMatch(
        _ s: StremioStream,
        targetSeason: Int?,
        targetEpisode: Int?,
        targetTitle: String? = nil,
        seasonPeers: [VideoEpisode] = []
    ) -> Int {
        guard let targetSeason, let targetEpisode else { return 0 }
        let fileLine = extractStreamFileLine(s)
        let leafRaw = fileLine.components(separatedBy: CharacterSet(charactersIn: "/\\,")).last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let leafName = leafRaw.isEmpty ? fileLine : leafRaw
        var score = 0

        // 1) Bonus / Making-of / Extras : vérifiés sur le fichier final (jamais sur le dossier intégrale "(Livres I a VI + Bonus)")
        if leafName.range(of: "\\b(bonus|aux\\s+sources|making[\\s._-]*of|b[eê]tisier|featurette|interview|trailer|teaser|bande[\\s._-]*annonce|extras?|addendum)\\b", options: [.regularExpression, .caseInsensitive]) != nil {
            score -= 1400
        }
        // Compilations « Tome » (y compris collé : "S01tome2", "Tome 1", "tome_3") et multi-épisodes
        if fileLine.range(of: "(?:^|[^a-z])tome[\\s._-]*\\d+\\b", options: [.regularExpression, .caseInsensitive]) != nil {
            score -= 1600
        }
        if leafName.range(of: "s0*\\d{1,2}e0*\\d{1,3}\\s*[-–]\\s*e?0*\\d{1,3}\\b", options: [.regularExpression, .caseInsensitive]) != nil {
            score -= 1400
        }

        // 2) Vérification explicite Livre / Saison (ex. Kaamelott Livre III / Livre 5 / Livre 6 -> rejet STRICT pour Saison 1 !)
        let livreNum = parseRomanOrArabicLivre(leafName) ?? parseRomanOrArabicLivre(fileLine)
        if let livreNum, livreNum != targetSeason {
            score -= 2000
        }

        // 3) Vérification explicite SxxEyyy / 1x01 sur le fichier final puis sur la ligne complète
        let seCaps = firstRegexCaptures("(?:^|[^a-z0-9])s0*(\\d{1,2})[\\s._-]*e0*(\\d{1,3})(?:[^0-9]|$)", in: leafName)
            ?? firstRegexCaptures("(?:^|[^a-z0-9])(\\d{1,2})x0*(\\d{1,3})(?:[^0-9]|$)", in: leafName)
            ?? firstRegexCaptures("(?:^|[^a-z0-9])s0*(\\d{1,2})[\\s._-]*e0*(\\d{1,3})(?:[^0-9]|$)", in: fileLine)
            ?? firstRegexCaptures("(?:^|[^a-z0-9])(\\d{1,2})x0*(\\d{1,3})(?:[^0-9]|$)", in: fileLine)
        if let caps = seCaps, caps.count >= 2, let fS = Int(caps[0]), let fE = Int(caps[1]) {
            if fS == targetSeason && fE == targetEpisode { score += 520 }
            else { score -= 2000 }
        } else {
            if let livreNum, livreNum == targetSeason {
                score += 260
            } else if livreNum == nil {
                let strippedRanges = fileLine.replacingOccurrences(of: "s0*\\d{1,2}\\s*[-–àa]\\s*s?0*\\d{1,2}", with: " ", options: [.regularExpression, .caseInsensitive])
                if let soloCaps = firstRegexCaptures("(?:^|[^a-z0-9])s0*(\\d{1,2})(?:[^a-z0-9]|$)", in: strippedRanges),
                   let fS = Int(soloCaps[0]), fS != targetSeason {
                    score -= 2000
                }
            }
            let baseNoExt = leafName.replacingOccurrences(of: "\\.[a-z0-9]{2,4}$", with: "", options: [.regularExpression, .caseInsensitive])
            let epCaps = firstRegexCaptures("^(?:ep(?:isode)?[\\s._-]*)?0*(\\d{1,3})(?:[\\s._-]+|$)", in: baseNoExt)
                ?? firstRegexCaptures("(?:^|[\\s._-])(?:ep(?:isode)?|e)[\\s._-]*0*(\\d{1,3})(?:[^0-9]|$)", in: baseNoExt)
            if let caps = epCaps, let rawE = caps.first, let fE = Int(rawE) {
                if fE == targetEpisode { score += 240 }
                else { score -= 1800 }
            }
        }

        // 4) Vérification par titre exact de l'épisode vs titres des autres épisodes de la même saison
        let normFile = normalizeTitleForEpMatch(leafName)
        let normTarget = normalizeTitleForEpMatch(targetTitle)
        if normTarget.count >= 3 && normTarget.range(of: "^episode \\d+$", options: .regularExpression) == nil {
            if normFile.contains(normTarget) {
                score += 360
            } else if seasonPeers.count > 1 {
                for peer in seasonPeers {
                    if peer.episode == targetEpisode { continue }
                    let pNorm = normalizeTitleForEpMatch(peer.title ?? peer.name)
                    if pNorm.count >= 6 && pNorm != normTarget && normFile.contains(pNorm) {
                        score -= 2000
                        break
                    }
                }
            }
        }
        return score
    }

    struct DisplayScreenCapabilities {
        let maxHeight: Int
        let supportsHdr: Bool
        let supportsDolbyVision: Bool
        let summaryLabel: String

        static func detect() -> DisplayScreenCapabilities {
            var maxH = 1080
            var hdr = false
            var dv = false
            #if canImport(UIKit)
            let nb = UIScreen.main.nativeBounds
            let longSide = max(nb.width, nb.height)
            let shortSide = min(nb.width, nb.height)
            if longSide >= 3200 || shortSide >= 1800 {
                maxH = 2160
            } else if shortSide >= 1000 || longSide >= 1700 {
                maxH = 1080
            } else {
                maxH = 720
            }
            #endif
            #if canImport(AVFoundation)
            let modes = AVPlayer.availableHDRModes
            if modes.contains(.dolbyVision) {
                dv = true
                hdr = true
            }
            if modes.contains(.hdr10) || modes.contains(.hlg) {
                hdr = true
            }
            #endif
            var parts: [String] = [maxH >= 2160 ? "4K (2160p)" : "\(maxH)p"]
            if dv { parts.append("Dolby Vision") }
            if hdr { parts.append("HDR") } else { parts.append("SDR (sans HDR)") }
            return DisplayScreenCapabilities(
                maxHeight: maxH,
                supportsHdr: hdr,
                supportsDolbyVision: dv,
                summaryLabel: parts.joined(separator: " • ")
            )
        }
    }

    struct StreamQualityAnalysis {
        let height: Int
        let isHdr: Bool
        let isDolbyVision: Bool
        let incompatibleReason: String?
    }

    static func analyzeStreamQuality(
        _ stream: StremioStream,
        caps: DisplayScreenCapabilities?,
        adaptToScreen: Bool = true,
        maxQualityPref: String = "auto"
    ) -> StreamQualityAnalysis {
        let b = streamBlob(stream)
        let height: Int
        if hasRegexWord(b, "\\b(2160p|4k|uhd)\\b") { height = 2160 }
        else if hasRegexWord(b, "\\b1080p\\b") { height = 1080 }
        else if hasRegexWord(b, "\\b720p\\b") { height = 720 }
        else if hasRegexWord(b, "\\b(480p|576p|sd)\\b") { height = 480 }
        else { height = 0 }

        let isDv = hasRegexWord(b, "\\b(dolby[\\s._-]*vision|dovi|dv)\\b")
        let isHdr = isDv || hasRegexWord(b, "\\b(hdr10\\+|hdr10|hdr|hlg)\\b")
        let prefLimit = Int(maxQualityPref)
        let effectiveMaxH: Int
        if let prefLimit, prefLimit > 0 { effectiveMaxH = prefLimit }
        else if adaptToScreen, let caps { effectiveMaxH = caps.maxHeight }
        else { effectiveMaxH = 2160 }

        var reason: String? = nil
        if height > effectiveMaxH {
            reason = height >= 2160 ? "4K" : "\(height)p"
        } else if adaptToScreen, let caps {
            if isDv && !caps.supportsDolbyVision { reason = "Dolby Vision" }
            else if isHdr && !caps.supportsHdr { reason = "HDR" }
        }
        return StreamQualityAnalysis(height: height, isHdr: isHdr, isDolbyVision: isDv, incompatibleReason: reason)
    }

    static func streamMatchesPreferredLanguage(
        _ stream: StremioStream,
        mode: PlaybackLanguageMode,
        originalLanguage: String? = nil,
        hasExternalFrenchSubs: Bool = false
    ) -> Bool {
        let b = streamBlob(stream)
        let orig = originalLanguage?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isMulti = b.contains("multi") || b.contains("dual")
        let isExpVost = b.contains("vostfr") || b.contains("subfr") || b.contains("subfrench") || hasRegexWord(b, "\\bstfr\\b")
        let hasFr = b.contains("truefrench") || b.contains("french") || b.contains("français") || b.contains("francais") || b.contains("🇫🇷")
            || hasRegexWord(b, "\\b(vff|vfq|vfi|vf2|vfb|vf|fre|fra|fr)\\b")
        let isVf: Bool
        if isExpVost && !isMulti && !hasRegexWord(b, "\\b(vff|vfq|vfi|truefrench|vf)\\b") { isVf = false }
        else if isMulti || hasFr { isVf = true }
        else { isVf = (orig == "fr" && !streamHasOtherForeignDubOnly(b, origIso: "fr")) }

        if mode == .vf { return isVf }
        if orig == "fr" { return isVf }
        if streamHasOtherForeignDubOnly(b, origIso: orig) { return false }
        if isExpVost || isMulti { return true }
        let isVfOnly = isVf && !isMulti && !isExpVost && !streamMatchesCountryTag(b, iso: orig)
        return (orig != nil && streamMatchesCountryTag(b, iso: orig)) || (hasExternalFrenchSubs && !isVfOnly)
    }

    // ==================== FIABILITÉ DES FLUX EN TEMPS RÉEL (PERSISTANCE + MASQUAGE HS + RENVOI EN DERNIÈRE POSITION) ====================
    struct StreamHealthRecord: Codable, Sendable {
        let alive: Bool
        let latencyMs: Int
        let checkedAt: Date
        let failures: Int
        let reason: String
    }

    private static let hardDeadReasons: Set<String> = ["http_404", "http_410", "http_451", "empty_body", "html_error", "error_page", "invalid_m3u8", "blocked_url"]

    private final class StreamHealthStore: @unchecked Sendable {
        private let lock = NSLock()
        private let defaultsKey = "pirateflix_stream_health_v2"
        private var map: [String: StreamHealthRecord] = [:]

        init() {
            if let data = UserDefaults.standard.data(forKey: defaultsKey),
               let decoded = try? JSONDecoder().decode([String: StreamHealthRecord].self, from: data) {
                let cutoff = Date().addingTimeInterval(-86400)
                map = decoded.filter { $0.value.checkedAt >= cutoff }
            }
        }

        func get(_ key: String) -> StreamHealthRecord? {
            lock.lock()
            defer { lock.unlock() }
            return map[key]
        }

        func set(_ key: String, record: StreamHealthRecord, persist: Bool = false) {
            lock.lock()
            if map.count > 1200 {
                let cutoff = Date().addingTimeInterval(-86400)
                map = map.filter { $0.value.checkedAt >= cutoff }
            }
            map[key] = record
            let toSave: [String: StreamHealthRecord]?
            if persist {
                let cutoff = Date().addingTimeInterval(-86400)
                let failedOnly = map.filter { !$0.value.alive && $0.value.checkedAt >= cutoff }
                let trimmed = failedOnly.sorted { $0.value.checkedAt > $1.value.checkedAt }.prefix(300)
                toSave = Dictionary(uniqueKeysWithValues: trimmed.map { ($0.key, $0.value) })
            } else {
                toSave = nil
            }
            lock.unlock()
            if let toSave, let encoded = try? JSONEncoder().encode(toSave) {
                UserDefaults.standard.set(encoded, forKey: defaultsKey)
            }
        }
    }

    private static let streamHealthStore = StreamHealthStore()

    private static func healthKey(for rawUrl: String?) -> String? {
        guard let u = rawUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty else { return nil }
        guard let comps = URLComponents(string: u), let host = comps.host?.lowercased() else { return u }
        let path = comps.path
        if let q = comps.query, q.count <= 160 {
            return "\(host)\(path)?\(q)"
        }
        return "\(host)\(path)"
    }

    private static func healthFingerprint(for stream: StremioStream?) -> String? {
        guard let stream else { return nil }
        let fn = stream.behaviorHints?.filename?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let firstDesc = stream.description?.split(whereSeparator: \.isNewline).first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        let firstTitle = stream.title?.split(whereSeparator: \.isNewline).first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        let raw = (fn.count >= 6 ? fn : (firstDesc.count >= 6 ? firstDesc : firstTitle))
        guard raw.count >= 6 else { return nil }
        let norm = raw.lowercased().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return "fp:\(String(norm.prefix(140)))"
    }

    private static func cooldownSeconds(for failures: Int, reason: String = "") -> TimeInterval {
        if hardDeadReasons.contains(reason) || failures >= 2 { return 86400 } // 24 h (masqué si d'autres flux sains existent)
        return 21600                                                          // 6 h (renvoyé en dernière position dès le 1er échec !)
    }

    private static func getHealthRecord(rawUrl: String?, stream: StremioStream? = nil) -> StreamHealthRecord? {
        let r1 = healthKey(for: rawUrl ?? stream?.url).flatMap { streamHealthStore.get($0) }
        let r2 = healthFingerprint(for: stream).flatMap { streamHealthStore.get($0) }
        if let r1, !r1.alive, let r2, !r2.alive { return r1.failures >= r2.failures ? r1 : r2 }
        if let r1, !r1.alive { return r1 }
        if let r2, !r2.alive { return r2 }
        return r1 ?? r2
    }

    static func reportStreamSuccess(_ rawUrl: String?, latencyMs: Int = 120, stream: StremioStream? = nil) {
        let rec = StreamHealthRecord(
            alive: true,
            latencyMs: max(1, latencyMs),
            checkedAt: Date(),
            failures: 0,
            reason: "runtime_ok"
        )
        if let k = healthKey(for: rawUrl ?? stream?.url) {
            streamHealthStore.set(k, record: rec, persist: true)
        }
        if let fk = healthFingerprint(for: stream) {
            streamHealthStore.set(fk, record: rec, persist: true)
        }
    }

    static func reportStreamFailure(_ rawUrl: String?, reason: String = "runtime_error", stream: StremioStream? = nil) {
        let uk = healthKey(for: rawUrl ?? stream?.url)
        let fk = healthFingerprint(for: stream)
        guard uk != nil || fk != nil else { return }
        let prev = getHealthRecord(rawUrl: rawUrl, stream: stream)
        let fails = min(8, (prev?.failures ?? 0) + 1)
        let rec = StreamHealthRecord(
            alive: false,
            latencyMs: 9999,
            checkedAt: Date(),
            failures: fails,
            reason: reason
        )
        if let uk { streamHealthStore.set(uk, record: rec, persist: true) }
        if let fk { streamHealthStore.set(fk, record: rec, persist: true) }
    }

    static func streamFailureTier(for stream: StremioStream) -> Int {
        // 0 = sain, 1 = échec récent (renvoyé en dernière position), 2 = HS / échecs répétés (masqué si d'autres flux sains existent)
        guard let rec = getHealthRecord(rawUrl: stream.url, stream: stream) else { return 0 }
        if rec.alive { return 0 }
        if Date().timeIntervalSince(rec.checkedAt) >= cooldownSeconds(for: rec.failures, reason: rec.reason) { return 0 }
        return (rec.failures >= 2 || hardDeadReasons.contains(rec.reason)) ? 2 : 1
    }

    static func isStreamCurrentlyQuarantined(_ rawUrl: String?, stream: StremioStream? = nil) -> Bool {
        guard let rec = getHealthRecord(rawUrl: rawUrl, stream: stream) else { return false }
        if rec.alive { return false }
        let elapsed = Date().timeIntervalSince(rec.checkedAt)
        return elapsed < cooldownSeconds(for: rec.failures, reason: rec.reason) && (rec.failures >= 2 || hardDeadReasons.contains(rec.reason))
    }

    // ==================== CONTINUITÉ AUTOMATIQUE DU FLUX FONCTIONNEL SUR LES ÉPISODES SUIVANTS ====================
    struct SeriesWorkingStreamProfile: Codable, Sendable {
        let bingeGroup: String
        let filenameTemplate: String
        let releaseGroup: String
        let provider: String
        let resolution: String
        let codec: String
        let sourceType: String
        let langTag: String
        let savedAt: Date
    }

    private final class SeriesWorkingStreamStore: @unchecked Sendable {
        private let lock = NSLock()
        private let defaultsKey = "pirateflix_series_working_stream_v1"
        private var map: [String: SeriesWorkingStreamProfile] = [:]

        init() {
            if let data = UserDefaults.standard.data(forKey: defaultsKey),
               let decoded = try? JSONDecoder().decode([String: SeriesWorkingStreamProfile].self, from: data) {
                let cutoff = Date().addingTimeInterval(-14 * 86400)
                map = decoded.filter { $0.value.savedAt >= cutoff }
            }
        }

        func get(_ key: String) -> SeriesWorkingStreamProfile? {
            lock.lock()
            defer { lock.unlock() }
            guard let rec = map[key], Date().timeIntervalSince(rec.savedAt) <= 14 * 86400 else { return nil }
            return rec
        }

        func set(_ key: String, profile: SeriesWorkingStreamProfile) {
            lock.lock()
            map[key] = profile
            let cutoff = Date().addingTimeInterval(-14 * 86400)
            let trimmed = map.filter { $0.value.savedAt >= cutoff }
                .sorted { $0.value.savedAt > $1.value.savedAt }
                .prefix(120)
            let toSave = Dictionary(uniqueKeysWithValues: trimmed.map { ($0.key, $0.value) })
            map = toSave
            lock.unlock()
            if let encoded = try? JSONEncoder().encode(toSave) {
                UserDefaults.standard.set(encoded, forKey: defaultsKey)
            }
        }
    }

    private static let seriesWorkingStreamStore = SeriesWorkingStreamStore()

    private static func canonicalSeriesContinuityKey(_ rawSeriesId: String?) -> String? {
        guard let raw = rawSeriesId?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let parts = raw.split(separator: ":").map(String.init)
        guard let first = parts.first, !first.isEmpty else { return nil }
        let lowFirst = first.lowercased()
        if (lowFirst == "tmdb" || lowFirst == "kitsu" || lowFirst == "mal"), parts.count >= 2 {
            return "series:\(lowFirst):\(parts[1])"
        }
        return "series:\(lowFirst)"
    }

    private static func extractSeriesStreamProfile(_ st: StremioStream) -> SeriesWorkingStreamProfile {
        let bg = st.behaviorHints?.bingeGroup?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawName = (st.name ?? "").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        let provider = String(
            rawName.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .replacingOccurrences(of: #"[^\w\s|+.-]"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(70)
        )
        let fn = st.behaviorHints?.filename?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let firstLine = (st.description ?? st.title ?? "").split(whereSeparator: \.isNewline).first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        let fileSrc = fn.count >= 6 ? fn : firstLine
        let lowFile = fileSrc.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let ft = String(
            lowFile
                .replacingOccurrences(of: #"\bs\d{1,2}[\s._-]*e\d{1,3}(?:[\s._-]*e?\d{1,3})?\b"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\b\d{1,2}x\d{1,3}\b"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\b(?:ep(?:isode)?|e)[\s._-]*0*\d{1,3}\b"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\b(?:saison|season|livre)[\s._-]*(?:[ivx]+|\d{1,2})\b"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"[^a-z0-9]+"#, with: ".", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                .prefix(120)
        )
        let noExt = fileSrc.replacingOccurrences(of: #"\.[a-z0-9]{2,4}$"#, with: "", options: [.regularExpression, .caseInsensitive])
        var rg = ""
        if let rx = try? NSRegularExpression(pattern: #"[-–\[]([A-Za-z0-9]{2,20})\]?$"#),
           let m = rx.firstMatch(in: noExt, range: NSRange(noExt.startIndex..., in: noExt)),
           let r = Range(m.range(at: 1), in: noExt) {
            let cand = String(noExt[r]).lowercased()
            let ignored = cand.range(of: #"^(x264|x265|h264|h265|hevc|avc|av1|1080p|2160p|720p|480p|webdl|dl|web|bluray|bdrip|brrip|hdtv|aac|ac3|eac3|dts|ddp|multi|vff|vfq|vf|vostfr|french|truefrench|10bit|hdr|dv)$"#, options: .regularExpression) != nil
            if !ignored { rg = cand }
        }
        let blob = "\(rawName) \(st.title ?? "") \(st.description ?? "") \(fn)".lowercased()
        let res: String = hasRegexWord(blob, #"\b(2160p|4k|uhd)\b"#) ? "2160p"
            : (hasRegexWord(blob, #"\b1080p\b"#) ? "1080p" : (hasRegexWord(blob, #"\b720p\b"#) ? "720p" : (hasRegexWord(blob, #"\b(480p|576p)\b"#) ? "480p" : "")))
        let codec: String = hasRegexWord(blob, #"\b(x265|h\.?265|hevc)\b"#) ? "hevc"
            : (hasRegexWord(blob, #"\b(x264|h\.?264|avc)\b"#) ? "x264" : (hasRegexWord(blob, #"\bav1\b"#) ? "av1" : ""))
        let src: String = hasRegexWord(blob, #"\bremux\b"#) ? "remux"
            : (hasRegexWord(blob, #"\b(blu[- ]?ray|bdrip|brrip)\b"#) ? "bluray"
            : (hasRegexWord(blob, #"\bweb[- .]?dl\b"#) ? "webdl"
            : (hasRegexWord(blob, #"\bweb[- .]?rip\b"#) ? "webrip"
            : (hasRegexWord(blob, #"\bhdtv\b"#) ? "hdtv" : ""))))
        let lng: String = hasRegexWord(blob, #"\b(truefrench|vff)\b"#) ? "vff"
            : (hasRegexWord(blob, #"\b(multi|dual)\b"#) ? "multi"
            : (hasRegexWord(blob, #"\bvfq\b"#) ? "vfq"
            : (hasRegexWord(blob, #"\bvostfr\b"#) ? "vostfr"
            : (hasRegexWord(blob, #"\b(french|vf|fr)\b"#) ? "french" : ""))))
        return SeriesWorkingStreamProfile(
            bingeGroup: bg, filenameTemplate: ft, releaseGroup: rg, provider: provider,
            resolution: res, codec: codec, sourceType: src, langTag: lng, savedAt: Date()
        )
    }

    static func saveWorkingSeriesStream(seriesId: String?, stream: StremioStream?) {
        guard let k = canonicalSeriesContinuityKey(seriesId), let stream, stream.playableURL != nil else { return }
        seriesWorkingStreamStore.set(k, profile: extractSeriesStreamProfile(stream))
    }

    static func getWorkingSeriesStream(seriesId: String?) -> SeriesWorkingStreamProfile? {
        guard let k = canonicalSeriesContinuityKey(seriesId) else { return nil }
        return seriesWorkingStreamStore.get(k)
    }

    static func scoreStreamContinuity(_ stream: StremioStream, saved: SeriesWorkingStreamProfile?) -> Int {
        guard let saved, streamFailureTier(for: stream) == 0 else { return 0 }
        let cur = extractSeriesStreamProfile(stream)
        var sc = 0
        if !saved.bingeGroup.isEmpty && !cur.bingeGroup.isEmpty {
            sc += (cur.bingeGroup == saved.bingeGroup) ? 520 : -120
        }
        let sameOrUnknownRg = saved.releaseGroup.isEmpty || cur.releaseGroup.isEmpty || cur.releaseGroup == saved.releaseGroup
        if saved.filenameTemplate.count >= 10 && !cur.filenameTemplate.isEmpty && sameOrUnknownRg {
            if cur.filenameTemplate == saved.filenameTemplate {
                sc += 440
            } else {
                let aToks = Set(saved.filenameTemplate.split(separator: ".").map(String.init).filter { $0.count >= 2 })
                let bToks = Set(cur.filenameTemplate.split(separator: ".").map(String.init).filter { $0.count >= 2 })
                if aToks.count >= 3 && bToks.count >= 3 {
                    let inter = aToks.intersection(bToks).count
                    let jaccard = Double(inter) / Double(aToks.count + bToks.count - inter)
                    if jaccard >= 0.72 { sc += Int(jaccard * 340.0) }
                }
            }
        }
        if !saved.releaseGroup.isEmpty && !cur.releaseGroup.isEmpty {
            sc += (cur.releaseGroup == saved.releaseGroup) ? 210 : -100
        }
        if !saved.provider.isEmpty && cur.provider == saved.provider { sc += 120 }
        if !saved.resolution.isEmpty && cur.resolution == saved.resolution { sc += 45 }
        if !saved.sourceType.isEmpty && cur.sourceType == saved.sourceType { sc += 35 }
        if !saved.codec.isEmpty && cur.codec == saved.codec { sc += 30 }
        if !saved.langTag.isEmpty && cur.langTag == saved.langTag { sc += 45 }
        return max(0, sc)
    }

    static func isTrustedUpdateURL(_ urlString: String?) -> Bool {
        guard let s = urlString?.trimmingCharacters(in: .whitespacesAndNewlines),
              let u = URL(string: s),
              u.scheme?.lowercased() == "https",
              let host = u.host?.lowercased() else { return false }
        if host == "github.com" {
            return u.path.lowercased().hasPrefix("/b8df8ty7fw-art/pinceflix/releases/")
        }
        if host == "b8df8ty7fw-art.github.io" {
            return u.path.lowercased().hasPrefix("/pinceflix")
        }
        return false
    }

    func probeStreamHealth(rawUrl: String, isLiveTv: Bool) async -> StreamHealthRecord {
        let key = Self.healthKey(for: rawUrl)
        let now = Date()
        if let key, let cached = Self.streamHealthStore.get(key) {
            let ttl: TimeInterval = cached.alive ? 180 : Self.cooldownSeconds(for: cached.failures)
            if now.timeIntervalSince(cached.checkedAt) < ttl {
                return cached
            }
        }
        let dummy = StremioStream(name: nil, title: nil, description: nil, url: rawUrl)
        guard dummy.isSafeDirectStream(allowHttpLiveTv: isLiveTv), let url = URL(string: rawUrl) else {
            let rec = StreamHealthRecord(alive: false, latencyMs: 0, checkedAt: now, failures: 3, reason: "blocked_url")
            if let key { Self.streamHealthStore.set(key, record: rec) }
            return rec
        }
        let isHls = isLiveTv || rawUrl.lowercased().contains(".m3u8")
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: isLiveTv ? 3.0 : 4.5)
        req.httpMethod = "GET"
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        req.setValue(isHls ? "bytes=0-4095" : "bytes=0-1023", forHTTPHeaderField: "Range")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        req.setValue(nil, forHTTPHeaderField: "Referer")
        req.setValue(nil, forHTTPHeaderField: "Origin")
        req.httpShouldHandleCookies = false

        let t0 = ProcessInfo.processInfo.systemUptime
        let result: StreamHealthRecord
        do {
            let (data, resp) = try await session.data(for: req)
            let ms = max(1, Int((ProcessInfo.processInfo.systemUptime - t0) * 1000.0))
            let http = resp as? HTTPURLResponse
            let code = http?.statusCode ?? 0
            let ct = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let prevFails = key.flatMap { Self.streamHealthStore.get($0)?.failures } ?? 0
            // Seuls les codes PROUVÉS HS (404, 410, 451, ou 5xx sur TV en direct) masquent un flux :
            // 401/403/405/429 (anti-bot/Range refusé/débrideur) restent VISIBLES pour ne JAMAIS masquer un flux fonctionnel !
            let isHardDeadHttp = (code == 404 || code == 410 || code == 451) || (isLiveTv && code >= 500)
            let isAmbiguousHttp = (code == 401 || code == 403 || code == 405 || code == 416 || code == 429 || (!isLiveTv && code >= 500))
            if isHardDeadHttp {
                result = StreamHealthRecord(alive: false, latencyMs: ms, checkedAt: Date(), failures: min(6, prevFails + 1), reason: "http_\(code)")
            } else if isAmbiguousHttp {
                result = StreamHealthRecord(alive: true, latencyMs: ms + 600, checkedAt: Date(), failures: 0, reason: "uncertain_keep_\(code)")
            } else if !(200...299).contains(code) {
                result = StreamHealthRecord(alive: true, latencyMs: ms + 500, checkedAt: Date(), failures: 0, reason: "uncertain_\(code)")
            } else if ct.contains("text/html") || ct.contains("application/xhtml") || ct.contains("application/json") {
                let prefixData = data.prefix(512)
                let headStr = (String(data: prefixData, encoding: .utf8) ?? "").lowercased()
                let explicitDead = headStr.contains("not found") || headStr.contains("expired") || headStr.contains("deleted") || headStr.contains("404") || headStr.contains("no longer")
                if explicitDead || isLiveTv {
                    result = StreamHealthRecord(alive: false, latencyMs: ms, checkedAt: Date(), failures: min(6, prevFails + 1), reason: "html_error")
                } else {
                    result = StreamHealthRecord(alive: true, latencyMs: ms + 500, checkedAt: Date(), failures: 0, reason: "uncertain_html_keep")
                }
            } else if data.count < 16 {
                result = StreamHealthRecord(alive: false, latencyMs: ms, checkedAt: Date(), failures: min(6, prevFails + 1), reason: "empty_body")
            } else {
                let prefixData = data.prefix(512)
                let headStr = (String(data: prefixData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let invalidM3u8 = isHls && (ct.contains("mpegurl") || rawUrl.lowercased().contains(".m3u8")) && !headStr.contains("#EXTM3U")
                if invalidM3u8 {
                    result = StreamHealthRecord(alive: false, latencyMs: ms, checkedAt: Date(), failures: min(6, prevFails + 1), reason: "invalid_m3u8")
                } else {
                    // Flux vivant et valide -> ré-activé automatiquement !
                    result = StreamHealthRecord(alive: true, latencyMs: ms, checkedAt: Date(), failures: 0, reason: "ok")
                }
            }
        } catch {
            let ms = max(1, Int((ProcessInfo.processInfo.systemUptime - t0) * 1000.0))
            // Un timeout sur une première résolution débrideur (AllDebrid/AIOStreams) n'est PAS une preuve de flux mort :
            // on garde visible (latence pénalisée) pour les films/séries, et on ne masque qu'en TV en direct !
            if isLiveTv {
                let prevFails = key.flatMap { Self.streamHealthStore.get($0)?.failures } ?? 0
                result = StreamHealthRecord(alive: false, latencyMs: ms, checkedAt: Date(), failures: min(6, prevFails + 1), reason: "network_timeout")
            } else {
                result = StreamHealthRecord(alive: true, latencyMs: ms + 1200, checkedAt: Date(), failures: 0, reason: "timeout_keep")
            }
        }
        if let key { Self.streamHealthStore.set(key, record: result) }
        return result
    }

    func filterHealthyStreamsRealtime(_ streams: [StremioStream], isLiveTv: Bool, maxProbe: Int = 8) async -> [StremioStream] {
        guard !streams.isEmpty else { return streams }
        let safeOnly = streams.filter { $0.isSafeDirectStream(allowHttpLiveTv: isLiveTv) && $0.playableURL != nil }
        guard !safeOnly.isEmpty else { return [] }

        var healthyPool: [StremioStream] = []
        var demotedPool: [StremioStream] = []
        var hiddenPool: [StremioStream] = []
        for st in safeOnly {
            let tier = Self.streamFailureTier(for: st)
            if tier == 0 { healthyPool.append(st) }
            else if tier == 1 { demotedPool.append(st) }
            else { hiddenPool.append(st) }
        }
        let pool = !healthyPool.isEmpty ? healthyPool : (!demotedPool.isEmpty ? demotedPool : hiddenPool)
        let tailDemoted = !healthyPool.isEmpty ? demotedPool : []

        let toProbe = Array(pool.prefix(maxProbe))
        let remainder = pool.count > maxProbe ? Array(pool.dropFirst(maxProbe)) : []

        let probed: [(idx: Int, st: StremioStream, rec: StreamHealthRecord)] = await withTaskGroup(of: (Int, StremioStream, StreamHealthRecord).self) { group in
            for (idx, st) in toProbe.enumerated() {
                group.addTask {
                    guard let u = st.url else {
                        return (idx, st, StreamHealthRecord(alive: false, latencyMs: 9999, checkedAt: Date(), failures: 1, reason: "no_url"))
                    }
                    let rec = await self.probeStreamHealth(rawUrl: u, isLiveTv: isLiveTv)
                    return (idx, st, rec)
                }
            }
            var out: [(Int, StremioStream, StreamHealthRecord)] = []
            for await item in group { out.append(item) }
            return out
        }

        let aliveProbed = probed
            .filter { $0.rec.alive }
            .sorted { $0.rec.latencyMs < $1.rec.latencyMs }
            .map(\.st)

        if !aliveProbed.isEmpty {
            return aliveProbed + remainder + tailDemoted
        }
        if !remainder.isEmpty { return remainder + tailDemoted }

        let softFallback = probed
            .filter { !Self.hardDeadReasons.contains($0.rec.reason) }
            .sorted { $0.idx < $1.idx }
            .map(\.st)
        let combined = softFallback + tailDemoted
        return combined.isEmpty ? safeOnly : combined
    }

    // ==================== VÉRIFICATION STRICTE TITRE / ANNÉE / SUITE / SAMPLE ====================
    private static let titleStopWords: Set<String> = [
        "the", "and", "for", "with", "from", "into", "that", "this", "les", "des", "une", "pour", "dans",
        "avec", "sur", "par", "aux", "que", "qui", "est", "sont", "film", "movie", "serie", "series"
    ]

    static func extractYearInt(from raw: String?) -> Int? {
        guard let raw, !raw.isEmpty,
              let rx = try? NSRegularExpression(pattern: #"\b(19[2-9]\d|20[0-3]\d)\b"#),
              let m = rx.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let r = Range(m.range(at: 1), in: raw) else { return nil }
        return Int(raw[r])
    }

    private static func extractTitleTokens(_ raw: String?) -> Set<String> {
        guard let raw, !raw.isEmpty else { return [] }
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let cleaned = folded.replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
        let parts = cleaned.split(separator: " ").map(String.init)
        return Set(parts.filter { $0.count >= 3 && !titleStopWords.contains($0) && !$0.allSatisfy(\.isNumber) })
    }

    private static func extractStreamTitleStem(_ stream: StremioStream) -> String {
        let firstTitleLine = stream.title?.split(whereSeparator: \.isNewline).first.map(String.init)
        let firstDescLine = stream.description?.split(whereSeparator: \.isNewline).first.map(String.init)
        let raw = (stream.behaviorHints?.filename?.isEmpty == false ? stream.behaviorHints?.filename : nil)
            ?? (firstTitleLine?.isEmpty == false ? firstTitleLine : nil)
            ?? firstDescLine
            ?? ""
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let cutPattern = #"(?:\b(?:19[2-9]\d|20[0-3]\d)\b|\bS\d{1,2}E\d{1,3}\b|\b(?:2160p|1080p|720p|480p|4k|uhd|hdr|dv|dolby|bluray|bdrip|brrip|web[-.]?dl|webrip|hdtv|remux|french|truefrench|vff|vfq|vfi|multi|vostfr|x264|x265|h264|h265|hevc|av1|aac|dts|ac3|ddp)\b)"#
        let base: String
        if let rx = try? NSRegularExpression(pattern: cutPattern, options: .caseInsensitive),
           let m = rx.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           m.range.location > 2,
           let idx = Range(m.range, in: trimmed)?.lowerBound {
            base = String(trimmed[..<idx])
        } else {
            base = trimmed
        }
        return base
            .replacingOccurrences(of: #"\.[a-z0-9]{2,4}$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func scoreStreamContentMatch(
        _ stream: StremioStream,
        mediaTitle: String?,
        mediaType: String?,
        mediaYear: Int?,
        originalTitle: String? = nil
    ) -> Int {
        let blob = "\(stream.behaviorHints?.filename ?? "") \(stream.title ?? "") \(stream.description ?? "")"
        guard !blob.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return 0 }

        if blob.range(of: #"(?:\bsample\b|\btrailer\b|\bteaser\b|\bbande[\s._-]*annonce\b|\bmaking[\s._-]*of\b|\bdeleted[\s._-]*scenes?\b|\bfeaturette\b|\bpreview\b)"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return -2200
        }

        let isMovie = mediaType?.lowercased() == "movie"
        if isMovie && blob.range(of: #"(?:\bS\d{1,2}[\s._-]*E\d{1,3}\b|\b\d{1,2}x\d{2}\b|\b(?:saison|season)[\s._-]*\d{1,2}\b|\bcomplete[\s._-]*series\b|\bintegrale\b)"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return -2000
        }

        var score = 0
        if isMovie, let mediaYear, (1920...2035).contains(mediaYear) {
            if let rx = try? NSRegularExpression(pattern: #"(?:^|[\s._\-\(\[])((?:19[2-9]\d|20[0-3]\d))(?:$|[\s._\-\)\]])"#) {
                let matches = rx.matches(in: blob, range: NSRange(blob.startIndex..., in: blob))
                var years: Set<Int> = []
                for m in matches {
                    if let r = Range(m.range(at: 1), in: blob), let y = Int(blob[r]), (1920...2035).contains(y) {
                        years.insert(y)
                    }
                }
                if !years.isEmpty {
                    if years.contains(where: { abs($0 - mediaYear) <= 1 }) {
                        score += 80
                    } else {
                        return -1800
                    }
                }
            }
        }

        if isMovie, let mediaTitle, !mediaTitle.isEmpty {
            let wantedCombined = "\(mediaTitle) \(originalTitle ?? "")"
            let sequelPattern = #"(?:\b(?:part|partie|vol(?:ume)?|chapitre|chapter|tome|episode)[\s._-]*(?:[2-9]|ii|iii|iv|v|vi)\b|\b(?:ii|iii|iv)\b)"#
            let wantedHasSequel = wantedCombined.range(of: sequelPattern, options: [.regularExpression, .caseInsensitive]) != nil
                || wantedCombined.range(of: #"(?:^|\s)[2-9](?:\s|$)"#, options: .regularExpression) != nil
            if !wantedHasSequel {
                let stem = extractStreamTitleStem(stream)
                if !stem.isEmpty && stem.range(of: sequelPattern, options: [.regularExpression, .caseInsensitive]) != nil {
                    return -1700
                }
            }
        }

        let wantedTokens = extractTitleTokens(mediaTitle).union(extractTitleTokens(originalTitle))
        if !wantedTokens.isEmpty {
            let stem = extractStreamTitleStem(stream)
            let stemTokens = extractTitleTokens(stem)
            if !stemTokens.isEmpty {
                let overlap = wantedTokens.intersection(stemTokens).count
                if overlap > 0 {
                    score += 150 + min(100, overlap * 25)
                } else if stemTokens.count >= 2 {
                    if (originalTitle?.isEmpty == false) || score < 80 {
                        return -1600
                    }
                }
            }
        }

        return score
    }

    static func filterAndSortStreamsForEpisode(
        _ streams: [StremioStream],
        targetSeason: Int?,
        targetEpisode: Int?,
        targetTitle: String? = nil,
        seasonPeers: [VideoEpisode] = [],
        preferredMode: PlaybackLanguageMode? = nil,
        originalLanguage: String? = nil,
        subtitles: [StremioSubtitle] = [],
        screenCaps: DisplayScreenCapabilities? = nil,
        adaptToScreen: Bool = true,
        hideIncompatibleQuality: Bool = false,
        maxQualityPref: String = "auto",
        mediaTitle: String? = nil,
        mediaType: String? = nil,
        mediaYear: Int? = nil,
        originalTitle: String? = nil,
        seriesId: String? = nil
    ) -> [StremioStream] {
        guard !streams.isEmpty else { return streams }

        let savedSeriesProf = getWorkingSeriesStream(seriesId: seriesId)
        // 0) Écarte les flux HS / en échecs répétés (masqués tant qu'il existe au moins 1 flux sain/non masqué)
        let nonQuarantined = streams.filter { !isStreamCurrentlyQuarantined($0.url, stream: $0) }
        let baseList = nonQuarantined.isEmpty ? streams : nonQuarantined

        // 1) Filtrage STRICT par contenu (titre/année/suite/sample) ET par épisode (séries)
        let scored = baseList.map { st -> (st: StremioStream, epSc: Int) in
            let cSc = scoreStreamContentMatch(st, mediaTitle: mediaTitle, mediaType: mediaType, mediaYear: mediaYear, originalTitle: originalTitle)
            let eSc: Int
            if let targetSeason, let targetEpisode {
                eSc = scoreStreamEpisodeMatch(st, targetSeason: targetSeason, targetEpisode: targetEpisode, targetTitle: targetTitle, seasonPeers: seasonPeers)
            } else {
                eSc = 0
            }
            let combined = (cSc <= -1500 || eSc <= -1500) ? min(cSc, eSc) : (cSc + eSc)
            return (st: st, epSc: combined)
        }
        let hasVerified = scored.contains(where: { $0.epSc >= 100 })
        let hasClean = scored.contains(where: { $0.epSc >= 0 })
        let nonMismatch = scored.filter { $0.epSc > -500 }
        var kept = scored
        if hasVerified { kept = scored.filter { $0.epSc > -300 } }
        else if hasClean { kept = nonMismatch }
        else if !nonMismatch.isEmpty { kept = nonMismatch }
        let epAnnotated = kept.isEmpty ? scored : kept

        // 2) Adaptation écran (4K / HDR / Dolby Vision) + langue préférée en premier (filet de sécurité anti-liste vide)
        let hasExtFr = subtitles.contains(where: \.isFrench)
        let effectivePrefMode: PlaybackLanguageMode? = isFrenchOriginalIso(originalLanguage) ? .vf : preferredMode
        let shouldFilter = (adaptToScreen && screenCaps != nil) || (maxQualityPref != "auto" && Int(maxQualityPref) != nil)
        let analyzed = epAnnotated.enumerated().map { (idx, entry) in
            let qa = shouldFilter
                ? analyzeStreamQuality(entry.st, caps: screenCaps, adaptToScreen: adaptToScreen, maxQualityPref: maxQualityPref)
                : StreamQualityAnalysis(height: 0, isHdr: false, isDolbyVision: false, incompatibleReason: nil)
            let langMatch = effectivePrefMode.map {
                streamMatchesPreferredLanguage(entry.st, mode: $0, originalLanguage: originalLanguage, hasExternalFrenchSubs: hasExtFr)
            } ?? false
            let failTier = streamFailureTier(for: entry.st)
            let rawCont = scoreStreamContinuity(entry.st, saved: savedSeriesProf)
            let contSc = rawCont >= 220 ? rawCont : 0
            return (st: entry.st, idx: idx, epSc: entry.epSc, qa: qa, langMatch: langMatch, failTier: failTier, contSc: contSc)
        }

        let compatible = analyzed.filter { $0.qa.incompatibleReason == nil }
        let working = (hideIncompatibleQuality && shouldFilter && !compatible.isEmpty) ? compatible : analyzed

        return working.sorted { a, b in
            if a.failTier != b.failTier { return a.failTier < b.failTier }
            let bA = a.epSc >= 100 ? 2 : (a.epSc >= 0 ? 1 : 0)
            let bB = b.epSc >= 100 ? 2 : (b.epSc >= 0 ? 1 : 0)
            if bA != bB { return bA > bB }
            let cA = a.qa.incompatibleReason == nil ? 1 : 0
            let cB = b.qa.incompatibleReason == nil ? 1 : 0
            if cA != cB { return cA > cB }
            let lA = a.langMatch ? 1 : 0
            let lB = b.langMatch ? 1 : 0
            if lA != lB { return lA > lB }
            if a.contSc != b.contSc { return a.contSc > b.contSc }
            if a.epSc != b.epSc { return a.epSc > b.epSc }
            return a.idx < b.idx
        }.map(\.st)
    }

    static func selectStreamForLanguage(
        _ streams: [StremioStream],
        subtitles: [StremioSubtitle],
        mode: PlaybackLanguageMode,
        originalLanguage: String? = nil,
        seriesId: String? = nil
    ) -> StreamLanguageSelection {
        let orig = originalLanguage?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let voName = originalLanguageLabel(orig)
        guard !streams.isEmpty else {
            let msg = (orig == "fr")
                ? "Aucun flux VF n'a pu être trouvé pour ce contenu."
                : "Aucun flux VF ni VOSTFR (VO \(voName) sous-titrée français) n'a pu être trouvé pour ce contenu."
            return StreamLanguageSelection(streamIndex: 0, hasVf: false, hasVostfr: false, matchedRequested: false, unavailableMessage: msg)
        }

        let hasExtFrSubs = subtitles.contains(where: \.isFrench)
        func isMulti(_ b: String) -> Bool { b.contains("multi") || b.contains("dual") }
        func isExplicitVostfr(_ b: String) -> Bool {
            b.contains("vostfr") || b.contains("subfr") || b.contains("subfrench") || hasRegexWord(b, "\\bstfr\\b")
        }
        func hasFrenchTag(_ b: String) -> Bool {
            b.contains("truefrench") || b.contains("french") || b.contains("français") || b.contains("francais") || b.contains("🇫🇷")
                || hasRegexWord(b, "\\b(vff|vfq|vfi|vf2|vfb|vf|fre|fra|fr)\\b")
        }
        func isVfAudio(_ b: String) -> Bool {
            if isExplicitVostfr(b) && !isMulti(b) && !hasRegexWord(b, "\\b(vff|vfq|vfi|truefrench|vf)\\b") { return false }
            if isMulti(b) { return true }
            if hasFrenchTag(b) { return true }
            return orig == "fr" && !streamHasOtherForeignDubOnly(b, origIso: "fr")
        }
        func isVfOnly(_ b: String) -> Bool {
            isVfAudio(b) && !isMulti(b) && !isExplicitVostfr(b) && orig != "fr" && !streamMatchesCountryTag(b, iso: orig)
        }
        func isValidVostfr(_ b: String) -> Bool {
            if orig == "fr" { return isVfAudio(b) }
            if streamHasOtherForeignDubOnly(b, origIso: orig) { return false }
            if orig == "ar" {
                // Pour les séries/films arabes (Ramadan, etc.), autoriser directement la VO Arabe même sans sous-titres FR externes !
                if streamMatchesCountryTag(b, iso: "ar") || isMulti(b) || isExplicitVostfr(b) { return true }
                return !isVfOnly(b)
            }
            if isExplicitVostfr(b) { return true }
            if isMulti(b) { return true }
            if hasExtFrSubs && !isVfOnly(b) { return true }
            return false
        }

        let savedSeriesProf = getWorkingSeriesStream(seriesId: seriesId)
        let scoredVf: [(Int, Int)] = streams.indices.compactMap { idx in
            let st = streams[idx]
            let b = streamBlob(st)
            guard isVfAudio(b) else { return nil }
            let contSc = scoreStreamContinuity(st, saved: savedSeriesProf)
            var sc = -streamFailureTier(for: st) * 1500 + (contSc >= 220 ? min(720, contSc) : 0)
            if b.contains("vff") || b.contains("truefrench") { sc += 45 }
            if isMulti(b) { sc += 40 }
            if hasFrenchTag(b) { sc += 25 }
            if b.contains("vfq") { sc -= 5 }
            return (idx, sc)
        }.sorted { $0.1 > $1.1 }

        let scoredVostfr: [(Int, Int)] = streams.indices.compactMap { idx in
            let st = streams[idx]
            let b = streamBlob(st)
            guard isValidVostfr(b) else { return nil }
            let contSc = scoreStreamContinuity(st, saved: savedSeriesProf)
            var sc = -streamFailureTier(for: st) * 1500 + (contSc >= 220 ? min(720, contSc) : 0)
            if let orig, streamMatchesCountryTag(b, iso: orig) { sc += 55 }
            if isMulti(b) { sc += 45 }
            if isExplicitVostfr(b) { sc += 40 }
            if hasExtFrSubs && !isVfOnly(b) { sc += 20 }
            if let orig, orig != "en", hasRegexWord(b, "\\b(eng|english)\\b"), !isMulti(b), !streamMatchesCountryTag(b, iso: orig) { sc -= 35 }
            return (idx, sc)
        }.sorted { $0.1 > $1.1 }

        let hasVf = !scoredVf.isEmpty
        let hasVostfr = !scoredVostfr.isEmpty
        if !hasVf && !hasVostfr {
            let msg = (orig == "fr")
                ? "Aucun flux en version française (VF) n'a pu être trouvé parmi les sources disponibles."
                : "Aucun flux VF ni VOSTFR (VO \(voName) sous-titrée français) n'a pu être trouvé parmi les sources disponibles."
            return StreamLanguageSelection(streamIndex: 0, hasVf: false, hasVostfr: false, matchedRequested: false, unavailableMessage: msg)
        }

        switch mode {
        case .vf:
            if let top = scoredVf.first {
                return StreamLanguageSelection(streamIndex: top.0, hasVf: true, hasVostfr: hasVostfr, matchedRequested: true, unavailableMessage: nil)
            }
            return StreamLanguageSelection(streamIndex: scoredVostfr[0].0, hasVf: false, hasVostfr: true, matchedRequested: false, unavailableMessage: nil)
        case .vostfr:
            if let top = scoredVostfr.first {
                return StreamLanguageSelection(streamIndex: top.0, hasVf: hasVf, hasVostfr: true, matchedRequested: true, unavailableMessage: nil)
            }
            return StreamLanguageSelection(streamIndex: scoredVf[0].0, hasVf: true, hasVostfr: false, matchedRequested: false, unavailableMessage: nil)
        }
    }

    static func pickPreferredStreamIndex(
        _ streams: [StremioStream],
        mode: PlaybackLanguageMode,
        originalLanguage: String? = nil,
        hasExternalFrenchSubs: Bool = false,
        seriesId: String? = nil
    ) -> Int {
        guard streams.count > 1 else { return 0 }
        let fakeSubs: [StremioSubtitle] = hasExternalFrenchSubs ? [StremioSubtitle(id: "ext_fr", url: "https://local", lang: "fre")] : []
        return selectStreamForLanguage(streams, subtitles: fakeSubs, mode: mode, originalLanguage: originalLanguage, seriesId: seriesId).streamIndex
    }

    static func findAlternativeStreamIndex(
        _ streams: [StremioStream],
        currentIndex: Int,
        mode: PlaybackLanguageMode,
        originalLanguage: String? = nil,
        hasExternalFrenchSubs: Bool = false
    ) -> Int? {
        guard streams.count > 1 else { return nil }
        let others = streams.indices.filter { $0 != currentIndex }
        let mapped = others.map { streams[$0] }
        let fakeSubs: [StremioSubtitle] = hasExternalFrenchSubs ? [StremioSubtitle(id: "ext_fr", url: "https://local", lang: "fre")] : []
        let sel = selectStreamForLanguage(mapped, subtitles: fakeSubs, mode: mode, originalLanguage: originalLanguage)
        guard sel.matchedRequested, others.indices.contains(sel.streamIndex) else { return nil }
        return others[sel.streamIndex]
    }

    /// Bascule automatique intelligente vers le flux suivant en respectant strictement VF / VOSTFR / Audiodescription.
    static func pickNextCompatibleStreamIndex(
        _ streams: [StremioStream],
        excludedIndices: Set<Int>,
        mode: PlaybackLanguageMode,
        originalLanguage: String? = nil,
        hasExternalFrenchSubs: Bool = false,
        wantAudioDesc: Bool = false
    ) -> Int? {
        guard streams.count > 1 else { return nil }
        let allCandidates = streams.indices.filter { !excludedIndices.contains($0) && streams[$0].playableURL != nil }
        guard !allCandidates.isEmpty else { return nil }
        let healthyCandidates = allCandidates.filter { streamFailureTier(for: streams[$0]) == 0 }
        let nonHiddenCandidates = allCandidates.filter { streamFailureTier(for: streams[$0]) < 2 }
        let candidates = !healthyCandidates.isEmpty ? healthyCandidates : (!nonHiddenCandidates.isEmpty ? nonHiddenCandidates : allCandidates)

        if wantAudioDesc {
            let adScored = candidates.map { idx -> (Int, Int) in
                let s = streams[idx]
                let txt = "\(s.name ?? "") \(s.title ?? "") \(s.description ?? "")".lowercased()
                var score = 0
                if txt.range(of: "(?i)(?:\\b(?:ad|audiodescription|audio[\\s._-]*description)\\b|\\[\\s*ad\\s*\\])", options: .regularExpression) != nil { score += 220 }
                if txt.contains("nf") || txt.contains("netflix") || txt.contains("dsnp") || txt.contains("disney") || txt.contains("amzn") || txt.contains("web-dl") || txt.contains("webdl") { score += 70 }
                if txt.contains("multi") || txt.contains("vff") || txt.contains("truefrench") || txt.contains("french") { score += 45 }
                if txt.contains("vostfr") && !txt.contains("multi") { score -= 50 }
                return (idx, score)
            }.sorted { $0.1 > $1.1 }
            if let bestAd = adScored.first(where: { $0.1 > 0 }) {
                return bestAd.0
            }
        }

        let mapped = candidates.map { streams[$0] }
        let fakeSubs: [StremioSubtitle] = hasExternalFrenchSubs ? [StremioSubtitle(id: "ext_fr", url: "https://local", lang: "fre")] : []
        let sel = selectStreamForLanguage(mapped, subtitles: fakeSubs, mode: mode, originalLanguage: originalLanguage)
        if sel.matchedRequested, candidates.indices.contains(sel.streamIndex) {
            return candidates[sel.streamIndex]
        }
        return nil
    }
}

private struct TMDBFindResponse: Codable {
    let movie_results: [TMDBHit]?
    let tv_results: [TMDBHit]?
}

private struct TMDBHit: Codable {
    let id: Int
}

private struct TMDBDetailResponse: Codable {
    let title: String?
    let name: String?
    let overview: String?
    let poster_path: String?
    let backdrop_path: String?
    let release_date: String?
    let first_air_date: String?
    let imdb_id: String?
    let original_language: String?
    let origin_country: [String]?
    let genres: [TMDBGenre]?
    let external_ids: TMDBExternalIds?
    let runtime: Int?
    let status: String?
    let number_of_seasons: Int?
    let number_of_episodes: Int?
}

private struct TVMazeStatusLookup: Codable {
    let status: String?
}

private struct TMDBGenre: Codable {
    let name: String
}

struct TMDBFrenchEpisode: Codable {
    let episode_number: Int?
    let name: String?
    let overview: String?
    let still_path: String?
    let runtime: Int?
    let air_date: String?

    var stillURL: String? {
        still_path.map { "https://image.tmdb.org/t/p/w500\($0)" }
    }
}

private struct TMDBSeasonResponse: Codable {
    let episodes: [TMDBFrenchEpisode]?
}

struct HeroSlide: Identifiable, Hashable {
    let item: MetaPreview
    let badge: String
    var id: String { item.uniqueKey }
}

private struct TMDBListResponse: Codable {
    let results: [TMDBListItem]?
}

private struct TMDBListItem: Codable {
    let id: Int
    let title: String?
    let name: String?
    let overview: String?
    let poster_path: String?
    let backdrop_path: String?
    let release_date: String?
    let first_air_date: String?
    let vote_average: Double?

    func toMetaPreview(type: String) -> MetaPreview {
        let year = String((release_date ?? first_air_date ?? "").prefix(4))
        let rating = vote_average.map { String(format: "%.1f", $0) }
        return MetaPreview(
            id: "tmdb:\(id)",
            type: type,
            name: title ?? name ?? "Sans titre",
            poster: poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" },
            background: backdrop_path.map { "https://image.tmdb.org/t/p/w1280\($0)" },
            description: overview,
            releaseInfo: year.isEmpty ? nil : year,
            imdbRating: rating,
            genres: nil
        )
    }
}

private struct TMDBExternalIds: Codable {
    let imdb_id: String?
}

private struct GatewayConfig: Codable {
    let remuxUrl: String?
}

private struct SubExtractResponse: Codable {
    let ok: Bool?
    let subtitleTracks: [GatewaySubTrack]?
}

private struct GatewaySubTrack: Codable {
    let index: Int
    let lang: String
    let label: String
    let isFrench: Bool?
    let isForced: Bool?
    let url: String
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Traduction FR auto, Casting, Personnalités & Filmographie complète FR

private actor FrenchTranslationStore {
    private var cache: [String: String] = [:]
    func get(_ key: String) -> String? { cache[key] }
    func set(_ key: String, value: String) {
        cache[key] = value
        if cache.count > 1200 { cache.removeAll() }
    }
}

extension StremioClient {
    private static let frTrStore = FrenchTranslationStore()

    static func hasNonLatinScript(_ text: String?) -> Bool {
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return false }
        return t.range(of: #"[\u3040-\u30FF\u3400-\u4DBF\u4E00-\u9FFF\uAC00-\uD7AF\u0400-\u04FF\u0600-\u06FF\u0590-\u05FF\u0E00-\u0E7F\u0900-\u097F\u0370-\u03FF]"#, options: .regularExpression) != nil
    }

    static func needsFrenchTranslation(_ text: String?) -> Bool {
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), t.count >= 2 else { return false }
        if hasNonLatinScript(t) { return true }
        guard t.count >= 3 else { return false }
        let low = " \(t.lowercased()) "
        let frAccents = CharacterSet(charactersIn: "éèêëàâäîïôöùûüçœÉÈÊËÀÂÄÎÏÔÖÙÛÜÇŒ")
        let hasFrAccents = t.unicodeScalars.contains { frAccents.contains($0) }
        let frWords = [" le ", " la ", " les ", " des ", " une ", " dans ", " pour ", " avec ", " qui ", " est ", " sont ", " son ", " ses ", " mais ", " sur ", " aux ", " par ", " l'", " d'", " qu'", " n'", " c'"]
        let enWords = [" the ", " of ", " and ", " in ", " to ", " with ", " from ", " is ", " are ", " his ", " her ", " their ", " when ", " after ", " before ", " into ", " about ", " who ", " that ", " this ", " they ", " he ", " she ", " was ", " were ", " has ", " have ", " will ", " finds ", " must ", " life ", " world ", " death ", " battle ", " secret ", " episode ", " part ", " return ", " final ", " fight ", " attack ", " power ", " heaven ", " heavens ", " dark ", " night ", " day ", " king ", " war ", " appear ", " appears ", " android ", " androids ", " tremble ", " trembles ", " begins ", " rises ", " strikes ", " revenge ", " arrival ", " destiny ", " legend ", " shadow ", " fire ", " blood ", " truth ", " lies ", " heart ", " soul ", " time ", " end ", " last ", " first ", " new ", " old ", " home ", " away ", " back ", " down ", " out ", " over ", " under ", " never ", " forever ", " without ", " against ", " between ", " through ", " mystery ", " danger ", " trap ", " escape ", " hero ", " monster ", " warrior ", " dragon ", " earth ", " planet ", " space ", " future ", " past ", " dream ", " nightmare ", " game ", " over ", " dead ", " alive ", " save ", " kill ", " run ", " fall ", " rise ", " win ", " lose ", "'s "]
        let frHits = frWords.filter { low.contains($0) }.count
        let enHits = enWords.filter { low.contains($0) }.count
        if enHits >= 2 && frHits == 0 && !hasFrAccents { return true }
        if enHits >= 1 && frHits == 0 && !hasFrAccents && t.count <= 140 { return true }
        if t.count <= 95 && !hasFrAccents && frHits == 0 && t.range(of: #"[A-Za-z]"#, options: .regularExpression) != nil {
            if t.range(of: #"^(Episode|Épisode|S\d+E\d+)\s*\d*$"#, options: [.regularExpression, .caseInsensitive]) == nil {
                return true
            }
        }
        return false
    }

    func fetchRawString(_ urlString: String, headers: [String: String] = [:]) async -> String? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("PirateFlix/5.2.1 (https://github.com/b8df8ty7fw-art/PirateFlix)", forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private func fetchGoogleGtxFrench(q: String, sourceLang: String) async -> String? {
        guard let gtxTxt = await fetchRawString("https://translate.googleapis.com/translate_a/single?client=gtx&sl=\(sourceLang)&tl=fr&dt=t&q=\(q)"),
              let data = gtxTxt.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let sentences = root.first as? [Any] else { return nil }
        var joined = ""
        for s in sentences {
            if let pair = s as? [Any], let chunk = pair.first as? String { joined += chunk }
        }
        let tr = joined.trimmingCharacters(in: .whitespacesAndNewlines)
        return tr.isEmpty ? nil : tr
    }

    func translateToFrench(_ text: String) async -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return clean }
        if let cached = await Self.frTrStore.get(clean) { return cached }
        let clipped = String(clean.prefix(1400))
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=?/")
        let q = clipped.addingPercentEncoding(withAllowedCharacters: allowed) ?? clipped

        // 1) Google gtx en priorité (fiable sur les titres courts d'épisodes + lots multi-lignes + CJK -> FR)
        if let trAuto = await fetchGoogleGtxFrench(q: q, sourceLang: "auto") {
            var best = trAuto
            if trAuto.caseInsensitiveCompare(clean) == .orderedSame && Self.needsFrenchTranslation(clean) {
                if let trEn = await fetchGoogleGtxFrench(q: q, sourceLang: "en"), !trEn.isEmpty {
                    best = trEn
                }
            }
            if best.caseInsensitiveCompare(clean) != .orderedSame || !Self.needsFrenchTranslation(clean) {
                await Self.frTrStore.set(clean, value: best)
                return best
            }
        }

        // 2) Secours Google dict-chrome-ex
        if let gTxt = await fetchRawString("https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=en&tl=fr&q=\(q)"),
           let data = gTxt.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) {
            var translated: String?
            if let dict = json as? [String: Any], let arr = dict["value"] as? [Any], let first = arr.first as? String {
                translated = first
            } else if let arr = json as? [Any] {
                if let s = arr.first as? String { translated = s }
                else if let sub = arr.first as? [Any], let s = sub.first as? String { translated = s }
            }
            if let tr = translated?.trimmingCharacters(in: .whitespacesAndNewlines), !tr.isEmpty {
                await Self.frTrStore.set(clean, value: tr)
                return tr
            }
        }

        // 3) Secours MyMemory
        let qShort = String(clean.prefix(480)).addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        if let mmTxt = await fetchRawString("https://api.mymemory.translated.net/get?q=\(qShort)&langpair=en|fr"),
           let data = mmTxt.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let respData = obj["responseData"] as? [String: Any],
           let tr = (respData["translatedText"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !tr.isEmpty, !tr.uppercased().contains("MYMEMORY WARNING") {
            await Self.frTrStore.set(clean, value: tr)
            return tr
        }
        return clean
    }

    func translateSeasonEpisodesToFrench(episodes: [VideoEpisode], existing: [Int: TMDBFrenchEpisode]) async -> [Int: TMDBFrenchEpisode] {
        var result = existing
        var titlesToTranslate: [(Int, String)] = []
        var overviewsToTranslate: [(Int, String)] = []

        for ep in episodes {
            guard let num = ep.episode else { continue }
            let curName = result[num]?.name ?? ep.title ?? ep.name
            let curOv = result[num]?.overview ?? ep.overview
            if let t = curName?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, Self.needsFrenchTranslation(t) {
                titlesToTranslate.append((num, t))
            }
            if let o = curOv?.trimmingCharacters(in: .whitespacesAndNewlines), !o.isEmpty, Self.needsFrenchTranslation(o) {
                overviewsToTranslate.append((num, o))
            }
        }

        // Traduction par lots de 10 titres en 1 seule requête HTTP
        for start in stride(from: 0, to: titlesToTranslate.count, by: 10) {
            let chunk = Array(titlesToTranslate[start..<min(start + 10, titlesToTranslate.count)])
            let joined = chunk.map { $0.1.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n")
            let trJoined = await translateToFrench(joined)
            let parts = trJoined.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts.count == chunk.count {
                for (i, (num, orig)) in chunk.enumerated() {
                    let prev = result[num]
                    let newTitle = parts[i].isEmpty ? orig : parts[i]
                    result[num] = TMDBFrenchEpisode(episode_number: num, name: newTitle, overview: prev?.overview, still_path: prev?.still_path, runtime: prev?.runtime, air_date: prev?.air_date)
                }
            } else {
                for (num, orig) in chunk {
                    let prev = result[num]
                    let newTitle = await translateToFrench(orig)
                    result[num] = TMDBFrenchEpisode(episode_number: num, name: newTitle, overview: prev?.overview, still_path: prev?.still_path, runtime: prev?.runtime, air_date: prev?.air_date)
                }
            }
        }

        for (num, ov) in overviewsToTranslate.prefix(24) {
            let trOv = await translateToFrench(ov)
            let prev = result[num]
            result[num] = TMDBFrenchEpisode(episode_number: num, name: prev?.name, overview: trOv, still_path: prev?.still_path, runtime: prev?.runtime, air_date: prev?.air_date)
        }

        return result
    }

    static func translateJobToFrench(_ job: String?) -> String {
        let j = (job ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if j.isEmpty { return "Acteur" }
        if (j.contains("director") || j.contains("directing") || j.contains("réalisat") || j.contains("realisat")) && !j.contains("art") { return "Réalisateur" }
        if j.contains("creator") || j.contains("showrunner") { return "Créateur" }
        if j.contains("writer") || j.contains("writing") || j.contains("screenplay") || j.contains("story") { return "Scénariste" }
        if j.contains("voice") || j.contains("seiy") || j.contains("doubl") { return "Doubleur / Voix" }
        if j.contains("producer") || j.contains("production") { return "Producteur" }
        if j.contains("composer") || j.contains("music") || j.contains("sound") { return "Compositeur / Son" }
        if j.contains("editing") || j.contains("editor") { return "Monteur" }
        if j.contains("camera") || j.contains("cinematograph") { return "Directeur photo" }
        if j.contains("actress") { return "Actrice" }
        if j.contains("acting") || j.contains("actor") || j.contains("cast") { return "Acteur" }
        return job ?? "Acteur"
    }

    func localizeCastMembersToFrench(_ members: [CastMember]) async -> [CastMember] {
        guard !members.isEmpty else { return members }
        var nameIndices: [(Int, String)] = []
        var charIndices: [(Int, String)] = []
        let enCharRe = try? NSRegularExpression(pattern: #"\b(voice|narrator|himself|herself|young|various|additional|uncredited|mother|father|king|queen|doctor|soldier|guard)\b"#, options: [.caseInsensitive])

        for (i, m) in members.enumerated() {
            if Self.hasNonLatinScript(m.name) { nameIndices.append((i, m.name)) }
            if let ch = m.character?.trimmingCharacters(in: .whitespacesAndNewlines), !ch.isEmpty {
                let range = NSRange(ch.startIndex..<ch.endIndex, in: ch)
                if Self.hasNonLatinScript(ch) || (enCharRe?.firstMatch(in: ch, range: range) != nil) {
                    charIndices.append((i, ch))
                }
            }
        }

        var fixedNames: [Int: String] = [:]
        for start in stride(from: 0, to: nameIndices.count, by: 12) {
            let chunk = Array(nameIndices[start..<min(start + 12, nameIndices.count)])
            let joined = chunk.map { $0.1 }.joined(separator: "\n")
            let tr = await translateToFrench(joined)
            let parts = tr.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts.count == chunk.count {
                for (j, item) in chunk.enumerated() {
                    fixedNames[item.0] = parts[j].isEmpty ? item.1 : parts[j]
                }
            } else {
                for item in chunk {
                    fixedNames[item.0] = await translateToFrench(item.1)
                }
            }
        }

        var fixedChars: [Int: String] = [:]
        for start in stride(from: 0, to: charIndices.count, by: 12) {
            let chunk = Array(charIndices[start..<min(start + 12, charIndices.count)])
            let joined = chunk.map { $0.1 }.joined(separator: "\n")
            let tr = await translateToFrench(joined)
            let parts = tr.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts.count == chunk.count {
                for (j, item) in chunk.enumerated() {
                    fixedChars[item.0] = parts[j].isEmpty ? item.1 : parts[j]
                }
            } else {
                for item in chunk {
                    fixedChars[item.0] = await translateToFrench(item.1)
                }
            }
        }

        return members.enumerated().map { i, m in
            CastMember(
                id: m.id,
                name: fixedNames[i] ?? m.name,
                roleFr: Self.translateJobToFrench(m.roleFr),
                character: fixedChars[i] ?? m.character,
                photoUrl: m.photoUrl,
                tmdbPersonId: m.tmdbPersonId,
                wikidataId: m.wikidataId
            )
        }
    }

    func fetchCredits(for item: MetaPreview, apiKey: String?, canonicalId: String? = nil) async -> [CastMember] {
        let isMovie = item.type == "movie"
        let targetId: String = {
            if let c = canonicalId, c.hasPrefix("tt") || c.hasPrefix("tmdb:") { return c }
            return item.id
        }()
        var out: [CastMember] = []
        var seen = Set<String>()
        func appendUnique(_ m: CastMember) {
            let k = m.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !k.isEmpty, seen.insert(k).inserted else { return }
            out.append(m)
        }
        let isAnim = (item.genres ?? []).contains { $0.lowercased().contains("anim") }

        // 1) TMDB API directe si clé profil présente
        if let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            var tmdbId: Int? = targetId.lowercased().hasPrefix("tmdb:") ? Int(targetId.dropFirst(5)) : nil
            if tmdbId == nil && targetId.hasPrefix("tt") {
                if let fTxt = await fetchRawString("https://api.themoviedb.org/3/find/\(targetId)?api_key=\(key)&external_source=imdb_id&language=fr-FR"),
                   let d = fTxt.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                   let arr = obj[isMovie ? "movie_results" : "tv_results"] as? [[String: Any]],
                   let firstId = arr.first?["id"] as? Int, firstId > 0 {
                    tmdbId = firstId
                }
            }
            if let tid = tmdbId {
                let cUrl = isMovie
                    ? "https://api.themoviedb.org/3/movie/\(tid)/credits?api_key=\(key)&language=fr-FR"
                    : "https://api.themoviedb.org/3/tv/\(tid)/aggregate_credits?api_key=\(key)&language=fr-FR"
                if let cTxt = await fetchRawString(cUrl),
                   let d = cTxt.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    if let crew = obj["crew"] as? [[String: Any]] {
                        for c in crew {
                            let rawJob = (c["job"] as? String) ?? ((c["jobs"] as? [[String: Any]])?.first?["job"] as? String) ?? ""
                            let lowJob = rawJob.lowercased()
                            if lowJob == "director" || lowJob == "creator" || lowJob == "screenplay" || lowJob == "writer" {
                                let nm = (c["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                let pid = c["id"] as? Int
                                let photo = (c["profile_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w300\($0)" }
                                appendUnique(CastMember(id: "tmdb_\(pid ?? 0)_\(nm)", name: nm, roleFr: Self.translateJobToFrench(rawJob), character: nil, photoUrl: photo, tmdbPersonId: pid, wikidataId: nil))
                            }
                            if out.count >= 5 { break }
                        }
                    }
                    if let cast = obj["cast"] as? [[String: Any]] {
                        for c in cast.prefix(22) {
                            let nm = (c["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            let pid = c["id"] as? Int
                            let rawChar = (c["character"] as? String) ?? ((c["roles"] as? [[String: Any]])?.first?["character"] as? String) ?? ""
                            let isVoice = isAnim || rawChar.lowercased().contains("voice")
                            let cleanChar = rawChar.replacingOccurrences(of: #"\s*\(voice\)"#, with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespacesAndNewlines)
                            let photo = (c["profile_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w300\($0)" }
                            appendUnique(CastMember(id: "tmdb_\(pid ?? 0)_\(nm)", name: nm, roleFr: isVoice ? "Doubleur / Voix" : "Acteur", character: cleanChar.isEmpty ? nil : cleanChar, photoUrl: photo, tmdbPersonId: pid, wikidataId: nil))
                        }
                    }
                }
            }
        }

        // 2) TMDB Elfhosted FR (gratuit, photos HD + réalisateurs + acteurs)
        if out.isEmpty && (targetId.hasPrefix("tt") || targetId.hasPrefix("tmdb:")) {
            let enc = targetId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? targetId
            if let txt = await fetchRawString("https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D/meta/\(item.type)/\(enc).json"),
               let d = txt.data(using: .utf8),
               let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let meta = root["meta"] as? [String: Any] {
                if let dirs = meta["director"] as? [String] {
                    for nm in dirs.prefix(3) {
                        appendUnique(CastMember(id: "dir_\(nm)", name: nm, roleFr: "Réalisateur", character: nil, photoUrl: nil, tmdbPersonId: nil, wikidataId: nil))
                    }
                }
                if let writers = meta["writer"] as? [String] {
                    for nm in writers.prefix(2) {
                        appendUnique(CastMember(id: "wr_\(nm)", name: nm, roleFr: "Scénariste", character: nil, photoUrl: nil, tmdbPersonId: nil, wikidataId: nil))
                    }
                }
                if let extras = meta["app_extras"] as? [String: Any], let cast = extras["cast"] as? [[String: Any]] {
                    for c in cast.prefix(20) {
                        let nm = (c["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let ch = (c["character"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let photo = (c["photo"] as? String).flatMap { $0.hasPrefix("http") ? $0 : nil }
                        let isVoice = isAnim || ch.lowercased().contains("voice")
                        let cleanCh = ch.replacingOccurrences(of: #"\s*\(voice\)"#, with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespacesAndNewlines)
                        appendUnique(CastMember(id: "cast_\(nm)", name: nm, roleFr: isVoice ? "Doubleur / Voix" : "Acteur", character: cleanCh.isEmpty ? nil : cleanCh, photoUrl: photo, tmdbPersonId: nil, wikidataId: nil))
                    }
                }
            }
        }

        // 3) Secours TVMaze + Cinemeta
        if out.isEmpty && !isMovie && targetId.hasPrefix("tt") {
            if let lTxt = await fetchRawString("https://api.tvmaze.com/lookup/shows?imdb=\(targetId)"),
               let ld = lTxt.data(using: .utf8),
               let lObj = try? JSONSerialization.jsonObject(with: ld) as? [String: Any],
               let showId = lObj["id"] as? Int, showId > 0,
               let cTxt = await fetchRawString("https://api.tvmaze.com/shows/\(showId)/cast"),
               let cd = cTxt.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: cd) as? [[String: Any]] {
                for row in arr.prefix(18) {
                    guard let p = row["person"] as? [String: Any], let nm = p["name"] as? String else { continue }
                    let ch = (row["character"] as? [String: Any])?["name"] as? String
                    let photo = (p["image"] as? [String: Any])?["medium"] as? String
                    appendUnique(CastMember(id: "tvm_\(nm)", name: nm, roleFr: isAnim ? "Doubleur / Voix" : "Acteur", character: ch, photoUrl: photo, tmdbPersonId: nil, wikidataId: nil))
                }
            }
        }
        if out.isEmpty && targetId.hasPrefix("tt") {
            if let cmTxt = await fetchRawString("https://v3-cinemeta.strem.io/meta/\(item.type)/\(targetId).json"),
               let cd = cmTxt.data(using: .utf8),
               let root = try? JSONSerialization.jsonObject(with: cd) as? [String: Any],
               let meta = root["meta"] as? [String: Any] {
                for nm in (meta["director"] as? [String] ?? []).prefix(3) {
                    appendUnique(CastMember(id: "cmd_\(nm)", name: nm, roleFr: "Réalisateur", character: nil, photoUrl: nil, tmdbPersonId: nil, wikidataId: nil))
                }
                for nm in (meta["cast"] as? [String] ?? []).prefix(14) {
                    appendUnique(CastMember(id: "cmc_\(nm)", name: nm, roleFr: "Acteur", character: nil, photoUrl: nil, tmdbPersonId: nil, wikidataId: nil))
                }
            }
        }
        return await localizeCastMembersToFrench(out)
    }

    func searchPeople(query: String, apiKey: String?) async -> [CastMember] {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2 else { return [] }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=?/")
        let enc = clean.addingPercentEncoding(withAllowedCharacters: allowed) ?? clean
        var out: [CastMember] = []
        var seen = Set<String>()

        if let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            if let txt = await fetchRawString("https://api.themoviedb.org/3/search/person?api_key=\(key)&language=fr-FR&query=\(enc)&include_adult=false"),
               let d = txt.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let arr = obj["results"] as? [[String: Any]] {
                for o in arr.prefix(10) {
                    let nm = (o["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !nm.isEmpty, seen.insert(nm.lowercased()).inserted else { continue }
                    let pid = o["id"] as? Int
                    let dept = Self.translateJobToFrench(o["known_for_department"] as? String)
                    let photo = (o["profile_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w300\($0)" }
                    out.append(CastMember(id: "tmdb_p_\(pid ?? 0)_\(nm)", name: nm, roleFr: dept, character: nil, photoUrl: photo, tmdbPersonId: pid, wikidataId: nil))
                }
            }
        }

        if out.isEmpty {
            let wUrl = "https://fr.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=\(enc)&gsrlimit=8&prop=pageimages|pageprops|description&ppprop=wikibase_item&piprop=thumbnail&pithumbsize=300&format=json"
            if let txt = await fetchRawString(wUrl),
               let d = txt.data(using: .utf8),
               let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let qObj = root["query"] as? [String: Any],
               let pages = qObj["pages"] as? [String: [String: Any]] {
                let sorted = pages.values.sorted { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }
                let cinemaKw = ["acteur", "actrice", "comédien", "comédienne", "réalisateur", "réalisatrice", "cinéaste", "doubleur", "doubleuse", "doublage", "seiyū", "seiyu", "scénariste", "producteur", "productrice", "animateur", "humoriste", "voix"]
                for p in sorted {
                    let title = (p["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let desc = (p["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let low = desc.lowercased()
                    guard cinemaKw.contains(where: { low.contains($0) }) else { continue }
                    guard !title.isEmpty, seen.insert(title.lowercased()).inserted else { continue }
                    let qid = (p["pageprops"] as? [String: Any])?["wikibase_item"] as? String
                    let photo = (p["thumbnail"] as? [String: Any])?["source"] as? String
                    let role = desc.isEmpty ? "Personnalité" : desc.prefix(1).uppercased() + desc.dropFirst()
                    out.append(CastMember(id: "wd_\(qid ?? title)", name: title, roleFr: role, character: nil, photoUrl: photo, tmdbPersonId: nil, wikidataId: qid))
                    if out.count >= 8 { break }
                }
            }
        }
        return await localizeCastMembersToFrench(out)
    }

    func searchRemoteDirectors(query: String, apiKey: String?) async -> [AlphanemaDirectorEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return [] }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=?/")
        let enc = q.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        var out: [AlphanemaDirectorEntry] = []
        var seen = Set<String>()

        if let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            if let txt = await fetchRawString("https://api.themoviedb.org/3/search/person?api_key=\(key)&language=fr-FR&query=\(enc)&page=1"),
               let data = txt.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let arr = obj["results"] as? [[String: Any]] {
                for p in arr {
                    let nm = (p["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let dept = (p["known_for_department"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    guard !nm.isEmpty, let pid = p["id"] as? Int, pid > 0 else { continue }
                    guard dept == "directing" || dept == "writing" || dept == "creator" else { continue }
                    if seen.insert(nm.lowercased()).inserted {
                        out.append(AlphanemaDirectorEntry(name: nm, tmdbId: pid, wikidataId: nil))
                    }
                }
            }
        }

        if let wdTxt = await fetchRawString("https://www.wikidata.org/w/api.php?action=wbsearchentities&search=\(enc)&language=fr&uselang=fr&type=item&limit=12&format=json"),
           let data = wdTxt.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let sr = root["search"] as? [[String: Any]] {
            var candidates: [(String, String)] = []
            for item in sr {
                if let qid = item["id"] as? String, qid.hasPrefix("Q"),
                   let lbl = (item["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !lbl.isEmpty {
                    candidates.append((qid, lbl))
                }
            }
            if !candidates.isEmpty {
                let ids = candidates.map(\.0).joined(separator: "|")
                if let entTxt = await fetchRawString("https://www.wikidata.org/w/api.php?action=wbgetentities&ids=\(ids)&props=claims&format=json"),
                   let eData = entTxt.data(using: .utf8),
                   let eRoot = try? JSONSerialization.jsonObject(with: eData) as? [String: Any],
                   let ents = eRoot["entities"] as? [String: [String: Any]] {
                    for (qid, label) in candidates {
                        guard let claims = ents[qid]?["claims"] as? [String: [[String: Any]]] else { continue }
                        let isHuman = (claims["P31"] ?? []).contains {
                            (($0["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any]).flatMap { ($0["value"] as? [String: Any])?["id"] as? String } == "Q5"
                        }
                        guard isHuman else { continue }
                        let isDir = (claims["P106"] ?? []).contains {
                            let val = (($0["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any]).flatMap { ($0["value"] as? [String: Any])?["id"] as? String }
                            return val == "Q2526255" || val == "Q3455803" || val == "Q2059704" || val == "Q19595175"
                        }
                        guard isDir else { continue }
                        let tmdbStr = ((claims["P4985"]?.first?["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any])?["value"] as? String
                        let tmdbInt = tmdbStr.flatMap { Int($0) }
                        if seen.insert(label.lowercased()).inserted {
                            out.append(AlphanemaDirectorEntry(name: label, tmdbId: tmdbInt, wikidataId: qid))
                        }
                    }
                }
            }
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func fetchPersonDetail(for person: CastMember, apiKey: String?) async -> PersonProfile {
        var name = person.name
        var photo = person.photoUrl
        var professionFr: String? = person.roleFr
        var birthInfoFr: String? = nil
        var bioFr: String? = nil
        var credits: [PersonCredit] = []
        var seenIds = Set<String>()
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=?/")

        var isDirectorProfile = person.isDirectorMode ||
            person.roleFr.lowercased().contains("réalisat") ||
            person.roleFr.lowercased().contains("direct")

        var features: [PersonCredit] = []
        var mediumFilms: [PersonCredit] = []
        var shortFilms: [PersonCredit] = []
        var dirSeries: [PersonCredit] = []
        var sagaSuggestions: [DirectorSagaSuggestion] = []

        func isStrictDirectorJob(_ job: String?) -> Bool {
            let l = (job ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return l == "director" || l == "co-director" || l == "series director" || l == "episode director" || l == "réalisateur" || l == "réalisatrice"
        }

        func sortByYearDesc(_ list: [PersonCredit]) -> [PersonCredit] {
            list.sorted { a, b in
                let ya = Int(a.year ?? "") ?? 0
                let yb = Int(b.year ?? "") ?? 0
                if ya != yb { return ya > yb }
                return a.preview.name.localizedCaseInsensitiveCompare(b.preview.name) == .orderedAscending
            }
        }

        func foldName(_ s: String) -> String {
            s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func directorNamesMatch(_ a: String, _ b: String) -> Bool {
            let fa = foldName(a)
            let fb = foldName(b)
            if fa.isEmpty || fb.isEmpty { return true }
            if fa == fb || fa.contains(fb) || fb.contains(fa) { return true }
            let sep = CharacterSet(charactersIn: " -'.")
            let ta = fa.components(separatedBy: sep).filter { $0.count >= 2 }
            let tb = fb.components(separatedBy: sep).filter { $0.count >= 2 }
            if ta.isEmpty || tb.isEmpty { return true }
            return ta.contains(where: { tb.contains($0) }) || (ta.last.map { fb.contains($0) } ?? false)
        }

        func isGenuineSagaLabel(_ lbl: String) -> Bool {
            let s = foldName(lbl)
            if s.isEmpty || s.range(of: #"^q\d+$"#, options: .regularExpression) != nil { return false }
            if s.range(of: #"\b(meilleurs? films?|best films?|top \d+|100 |liste des|palmares|selection officielle|festival|cannes|oscar|cesar|bbc|sight & sound|national film registry)\b"#, options: .regularExpression) != nil {
                return false
            }
            return true
        }

        if let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            func resolveTmdbPidByName() async -> Int? {
                let enc = person.name.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
                if let sTxt = await fetchRawString("https://api.themoviedb.org/3/search/person?api_key=\(key)&language=fr-FR&query=\(enc)"),
                   let d = sTxt.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                   let arr = obj["results"] as? [[String: Any]] {
                    if isDirectorProfile {
                        if let exactDir = arr.first(where: { ($0["known_for_department"] as? String)?.lowercased() == "directing" && directorNamesMatch(person.name, ($0["name"] as? String) ?? "") }),
                           let did = exactDir["id"] as? Int, did > 0 {
                            return did
                        }
                        if let dirMatch = arr.first(where: { ($0["known_for_department"] as? String)?.lowercased() == "directing" }),
                           let did = dirMatch["id"] as? Int, did > 0 {
                            return did
                        }
                    }
                    return arr.first?["id"] as? Int
                }
                return nil
            }
            var pid = person.tmdbPersonId
            if pid == nil { pid = await resolveTmdbPidByName() }
            if var activePid = pid {
                var dTxt = await fetchRawString("https://api.themoviedb.org/3/person/\(activePid)?api_key=\(key)&language=fr-FR&append_to_response=combined_credits")
                if let txt = dTxt, let rawData = txt.data(using: .utf8),
                   let parsed = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any],
                   let returnedName = parsed["name"] as? String,
                   !returnedName.isEmpty,
                   !directorNamesMatch(person.name, returnedName) {
                    if let fixed = await resolveTmdbPidByName(), fixed != activePid {
                        activePid = fixed
                        dTxt = await fetchRawString("https://api.themoviedb.org/3/person/\(activePid)?api_key=\(key)&language=fr-FR&append_to_response=combined_credits")
                    }
                }
                if let dTxt,
                   let data = dTxt.data(using: .utf8),
                   let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let n = d["name"] as? String, !n.isEmpty { name = n }
                    if let pp = d["profile_path"] as? String, !pp.isEmpty { photo = "https://image.tmdb.org/t/p/w300\(pp)" }
                    if let dept = d["known_for_department"] as? String, !dept.isEmpty {
                        if dept.lowercased() == "directing" { isDirectorProfile = true }
                        professionFr = Self.translateJobToFrench(dept)
                    }
                    let bday = Self.formatFrenchDate(d["birthday"] as? String)
                    let dday = Self.formatFrenchDate(d["deathday"] as? String)
                    let place = (d["place_of_birth"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let bParts = [
                        bday.map { "Né(e) le \($0)" },
                        dday.map { "Décédé(e) le \($0)" },
                        (place?.isEmpty == false ? place : nil)
                    ].compactMap { $0 }
                    if !bParts.isEmpty { birthInfoFr = bParts.joined(separator: " • ") }
                    if let b = (d["biography"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !b.isEmpty { bioFr = b }

                    if let comb = d["combined_credits"] as? [String: Any] {
                        let crewArr = comb["crew"] as? [[String: Any]] ?? []
                        let castArr = comb["cast"] as? [[String: Any]] ?? []

                        if isDirectorProfile && !crewArr.isEmpty {
                            var dirMoviesRaw: [(Int, [String: Any], PersonCredit)] = []
                            var dirSeriesRaw: [PersonCredit] = []
                            var seenDir = Set<String>()
                            for c in crewArr {
                                guard isStrictDirectorJob(c["job"] as? String) else { continue }
                                let mt = c["media_type"] as? String ?? ""
                                guard mt == "movie" || mt == "tv", let cid = c["id"] as? Int, cid > 0 else { continue }
                                let pType = (mt == "movie") ? "movie" : "series"
                                let k = "\(pType):tmdb:\(cid)"
                                guard seenDir.insert(k).inserted else { continue }
                                let title = ((mt == "movie" ? c["title"] : c["name"]) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !title.isEmpty else { continue }
                                let poster = (c["poster_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w500\($0)" }
                                let bg = (c["backdrop_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w1280\($0)" }
                                let relRaw = (mt == "movie" ? c["release_date"] : c["first_air_date"]) as? String ?? ""
                                let yr = relRaw.count >= 4 ? String(relRaw.prefix(4)) : nil
                                let vote = c["vote_average"] as? Double ?? 0
                                let preview = MetaPreview(
                                    id: "tmdb:\(cid)",
                                    type: pType,
                                    name: title,
                                    poster: poster,
                                    background: bg,
                                    description: nil,
                                    releaseInfo: Self.formatFrenchDate(relRaw) ?? yr,
                                    imdbRating: vote > 0 ? String(format: "%.1f", vote) : nil,
                                    genres: nil
                                )
                                let credit = PersonCredit(preview: preview, roleFr: "Réalisateur", year: yr)
                                if mt == "movie" { dirMoviesRaw.append((cid, c, credit)) }
                                else { dirSeriesRaw.append(credit) }
                            }

                            if !dirMoviesRaw.isEmpty || !dirSeriesRaw.isEmpty {
                                // Enrichit les durées exactes (Long/Moyen/Court) + sagas (belongs_to_collection) en parallèle
                                var toFetch: [Int] = []
                                directorMetaLock.lock()
                                for (mid, _, _) in dirMoviesRaw where directorMovieMetaCache[mid] == nil {
                                    toFetch.append(mid)
                                }
                                directorMetaLock.unlock()

                                let capped = Array(toFetch.prefix(75))
                                for chunkStart in stride(from: 0, to: capped.count, by: 8) {
                                    let chunk = Array(capped[chunkStart..<min(chunkStart + 8, capped.count)])
                                    await withTaskGroup(of: (Int, Int, Int?, String?)?.self) { group in
                                        for mid in chunk {
                                            group.addTask {
                                                guard let mTxt = await self.fetchRawString("https://api.themoviedb.org/3/movie/\(mid)?api_key=\(key)&language=fr-FR"),
                                                      let mData = mTxt.data(using: .utf8),
                                                      let mo = try? JSONSerialization.jsonObject(with: mData) as? [String: Any] else { return nil }
                                                let rt = mo["runtime"] as? Int ?? 0
                                                let col = mo["belongs_to_collection"] as? [String: Any]
                                                let colId = (col?["id"] as? Int).flatMap { $0 > 0 ? $0 : nil }
                                                let colName = (col?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                                                return (mid, rt, colId, colName)
                                            }
                                        }
                                        for await res in group {
                                            if let (mid, rt, colId, colName) = res {
                                                directorMetaLock.lock()
                                                directorMovieMetaCache[mid] = (rt, colId, colName)
                                                directorMetaLock.unlock()
                                            }
                                        }
                                    }
                                }

                                var metaSnapshot: [Int: (runtime: Int, colId: Int?, colName: String?)] = [:]
                                directorMetaLock.lock()
                                for (mid, _, _) in dirMoviesRaw {
                                    if let v = directorMovieMetaCache[mid] { metaSnapshot[mid] = v }
                                }
                                directorMetaLock.unlock()

                                let directedIds = Set(dirMoviesRaw.map(\.0))
                                var colRefs: [(Int, String, String)] = []
                                var seenColIds = Set<Int>()

                                for (mid, rawObj, baseCredit) in dirMoviesRaw {
                                    let info = metaSnapshot[mid]
                                    let rt = info?.runtime ?? 0
                                    if let cid = info?.colId, let cname = info?.colName, seenColIds.insert(cid).inserted {
                                        colRefs.append((cid, cname, baseCredit.preview.name))
                                    }
                                    let gIds = rawObj["genre_ids"] as? [Int] ?? []
                                    let isTvMovie = gIds.contains(10770)
                                    let enriched = PersonCredit(
                                        preview: baseCredit.preview,
                                        roleFr: rt > 0 ? "Réalisateur • \(rt) min" : "Réalisateur",
                                        year: baseCredit.year,
                                        runtimeMinutes: rt
                                    )
                                    if rt >= 1 && rt < 30 {
                                        shortFilms.append(enriched)
                                    } else if rt >= 30 && rt < 60 {
                                        mediumFilms.append(enriched)
                                    } else if rt >= 60 || isTvMovie {
                                        features.append(enriched)
                                    } else {
                                        let low = baseCredit.preview.name.lowercased()
                                        if low.contains("short") || low.contains("court") { shortFilms.append(enriched) }
                                        else { features.append(enriched) }
                                    }
                                }
                                dirSeries = sortByYearDesc(dirSeriesRaw)

                                // Récupère les sagas / franchises associées (ex : Alien³ -> toute la saga Alien !)
                                if !colRefs.isEmpty {
                                    await withTaskGroup(of: DirectorSagaSuggestion?.self) { group in
                                        for (colId, colName, srcTitle) in colRefs.prefix(6) {
                                            group.addTask {
                                                guard let cTxt = await self.fetchRawString("https://api.themoviedb.org/3/collection/\(colId)?api_key=\(key)&language=fr-FR"),
                                                      let cData = cTxt.data(using: .utf8),
                                                      let co = try? JSONSerialization.jsonObject(with: cData) as? [String: Any],
                                                      let parts = co["parts"] as? [[String: Any]] else { return nil }
                                                var sItems: [PersonCredit] = []
                                                for po in parts {
                                                    guard let pmId = po["id"] as? Int, pmId > 0, !directedIds.contains(pmId) else { continue }
                                                    let pTitle = (po["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                                    guard !pTitle.isEmpty else { continue }
                                                    let pPoster = (po["poster_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w500\($0)" }
                                                    let pBg = (po["backdrop_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w1280\($0)" }
                                                    let pRel = po["release_date"] as? String ?? ""
                                                    let pYr = pRel.count >= 4 ? String(pRel.prefix(4)) : nil
                                                    let pVote = po["vote_average"] as? Double ?? 0
                                                    let prev = MetaPreview(
                                                        id: "tmdb:\(pmId)",
                                                        type: "movie",
                                                        name: pTitle,
                                                        poster: pPoster,
                                                        background: pBg,
                                                        description: nil,
                                                        releaseInfo: Self.formatFrenchDate(pRel) ?? pYr,
                                                        imdbRating: pVote > 0 ? String(format: "%.1f", pVote) : nil,
                                                        genres: nil
                                                    )
                                                    sItems.append(PersonCredit(preview: prev, roleFr: colName, year: pYr))
                                                }
                                                guard !sItems.isEmpty else { return nil }
                                                let finalName = (co["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? colName
                                                return DirectorSagaSuggestion(
                                                    sagaName: finalName,
                                                    sourceWorkTitle: srcTitle,
                                                    items: sItems.sorted { (Int($0.year ?? "") ?? 9999) < (Int($1.year ?? "") ?? 9999) }
                                                )
                                            }
                                        }
                                        for await sug in group {
                                            if let sug { sagaSuggestions.append(sug) }
                                        }
                                    }
                                }

                                features = sortByYearDesc(features)
                                mediumFilms = sortByYearDesc(mediumFilms)
                                shortFilms = sortByYearDesc(shortFilms)
                                credits = features + mediumFilms + shortFilms + dirSeries
                                for cr in credits { seenIds.insert("\(cr.preview.type):\(cr.preview.id)") }
                            }
                        }

                        if credits.isEmpty {
                            var scored: [(Double, PersonCredit)] = []
                            func collect(_ list: [[String: Any]]?, isCrew: Bool) {
                                for c in list ?? [] {
                                    let mt = c["media_type"] as? String ?? ""
                                    guard mt == "movie" || mt == "tv", let cid = c["id"] as? Int, cid > 0 else { continue }
                                    let pType = (mt == "movie") ? "movie" : "series"
                                    let k = "\(pType):tmdb:\(cid)"
                                    guard seenIds.insert(k).inserted else { continue }
                                    let title = ((mt == "movie" ? c["title"] : c["name"]) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !title.isEmpty else { continue }
                                    let poster = (c["poster_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w500\($0)" }
                                    let bg = (c["backdrop_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w1280\($0)" }
                                    let relRaw = (mt == "movie" ? c["release_date"] : c["first_air_date"]) as? String ?? ""
                                    let yr = relRaw.count >= 4 ? String(relRaw.prefix(4)) : nil
                                    let vote = c["vote_average"] as? Double ?? 0
                                    let pop = (c["popularity"] as? Double ?? 0) + (poster != nil ? 20.0 : 0.0)
                                    let role: String = isCrew
                                        ? Self.translateJobToFrench(c["job"] as? String)
                                        : ((c["character"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Acteur")
                                    let preview = MetaPreview(
                                        id: "tmdb:\(cid)",
                                        type: pType,
                                        name: title,
                                        poster: poster,
                                        background: bg,
                                        description: nil,
                                        releaseInfo: Self.formatFrenchDate(relRaw) ?? yr,
                                        imdbRating: vote > 0 ? String(format: "%.1f", vote) : nil,
                                        genres: nil
                                    )
                                    scored.append((pop, PersonCredit(preview: preview, roleFr: role, year: yr)))
                                }
                            }
                            if isDirectorProfile {
                                collect(crewArr, isCrew: true)
                                collect(castArr, isCrew: false)
                            } else {
                                collect(castArr, isCrew: false)
                                collect(crewArr, isCrew: true)
                            }
                            credits = scored.sorted { $0.0 > $1.0 }.prefix(180).map(\.1)
                        }
                    }
                }
            }
        }

        // Wikipedia FR (biographie authentique FR + photo + Wikidata QID)
        var qid = person.wikidataId
        if bioFr == nil || Self.needsFrenchTranslation(bioFr) || qid == nil || photo == nil {
            let enc = person.name.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
            let wUrl = "https://fr.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=\(enc)&gsrlimit=3&prop=pageimages|pageprops|description|extracts&ppprop=wikibase_item&exintro=1&explaintext=1&exsentences=6&piprop=thumbnail&pithumbsize=320&format=json"
            if let txt = await fetchRawString(wUrl),
               let data = txt.data(using: .utf8),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let qObj = root["query"] as? [String: Any],
               let pages = qObj["pages"] as? [String: [String: Any]],
               let best = pages.values.min(by: { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }) {
                if photo == nil { photo = (best["thumbnail"] as? [String: Any])?["source"] as? String }
                if let wDesc = (best["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !wDesc.isEmpty,
                   (professionFr == nil || professionFr == "Acteur") {
                    professionFr = wDesc.prefix(1).uppercased() + wDesc.dropFirst()
                }
                if let extract = (best["extract"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !extract.isEmpty,
                   (bioFr == nil || Self.needsFrenchTranslation(bioFr)) {
                    bioFr = extract
                }
                if qid == nil {
                    qid = (best["pageprops"] as? [String: Any])?["wikibase_item"] as? String
                }
            }
        }
        if let b = bioFr, Self.needsFrenchTranslation(b) {
            bioFr = await translateToFrench(b)
        }

        // Filmographie gratuite Wikidata SPARQL (classée Long/Moyen/Court/Séries + Sagas filtrées si réalisateur !)
        if credits.isEmpty {
            if isDirectorProfile {
                func runDirSparql(for targetQid: String?) async -> [[String: [String: Any]]] {
                    guard let targetQid, targetQid.hasPrefix("Q") else { return [] }
                    let sparql = """
                    SELECT DISTINCT ?imdb ?itemLabel ?year ?duration ?isSeries ?isShort ?saga ?sagaLabel WHERE {
                      ?item wdt:P57 wd:\(targetQid) .
                      ?item wdt:P345 ?imdb .
                      FILTER(STRSTARTS(?imdb, "tt"))
                      OPTIONAL { ?item wdt:P577 ?d . BIND(YEAR(?d) AS ?year) }
                      OPTIONAL { ?item wdt:P2047 ?duration . }
                      OPTIONAL { ?item wdt:P31 ?t . FILTER(?t IN (wd:Q5398426, wd:Q581714, wd:Q63952888, wd:Q1107, wd:Q1259759)) . BIND("1" AS ?isSeries) }
                      OPTIONAL { ?item wdt:P31 ?ts . FILTER(?ts IN (wd:Q24862, wd:Q17517379, wd:Q202866)) . BIND("1" AS ?isShort) }
                      OPTIONAL { ?item wdt:P179 ?saga . ?saga wdt:P31 ?st . FILTER(?st IN (wd:Q24856, wd:Q196600, wd:Q21191270, wd:Q5398426, wd:Q7725310, wd:Q277759)) }
                      SERVICE wikibase:label { bd:serviceParam wikibase:language "fr,en". }
                    } ORDER BY DESC(?year) LIMIT 200
                    """
                    let spEnc = sparql.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
                    guard let spTxt = await fetchRawString("https://query.wikidata.org/sparql?format=json&query=\(spEnc)", headers: ["Accept": "application/sparql-results+json"]),
                          let data = spTxt.data(using: .utf8),
                          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let res = root["results"] as? [String: Any],
                          let bindings = res["bindings"] as? [[String: [String: Any]]] else { return [] }
                    return bindings
                }

                var bindings = await runDirSparql(for: qid)
                if bindings.isEmpty {
                    let enc = person.name.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
                    if let wfTxt = await fetchRawString("https://fr.wikipedia.org/w/api.php?action=query&titles=\(enc)&redirects=1&prop=pageprops&ppprop=wikibase_item&format=json"),
                       let wfData = wfTxt.data(using: .utf8),
                       let wfRoot = try? JSONSerialization.jsonObject(with: wfData) as? [String: Any],
                       let wfQ = wfRoot["query"] as? [String: Any],
                       let wfPages = wfQ["pages"] as? [String: [String: Any]],
                       let fixQid = wfPages.values.compactMap({ ($0["pageprops"] as? [String: Any])?["wikibase_item"] as? String }).first,
                       fixQid.hasPrefix("Q"), fixQid != qid {
                        qid = fixQid
                        bindings = await runDirSparql(for: qid)
                    }
                }
                var wdSagas: [(String, String, String)] = []
                var seenWdSagas = Set<String>()
                for b in bindings {
                    guard let imdb = b["imdb"]?["value"] as? String,
                          let label = b["itemLabel"]?["value"] as? String else { continue }
                    if label.range(of: #"^Q\d+$"#, options: .regularExpression) != nil { continue }
                    if let sagaUri = b["saga"]?["value"] as? String,
                       let sagaLbl = b["sagaLabel"]?["value"] as? String,
                       isGenuineSagaLabel(sagaLbl),
                       let sqid = sagaUri.split(separator: "/").last.map(String.init),
                       sqid.hasPrefix("Q"),
                       seenWdSagas.insert(sqid).inserted {
                        wdSagas.append((sqid, sagaLbl, label))
                    }
                    guard seenIds.insert(imdb).inserted else { continue }
                    let isSer = (b["isSeries"]?["value"] as? String) == "1"
                    let isSh = (b["isShort"]?["value"] as? String) == "1"
                    let dur = Int(Double((b["duration"]?["value"] as? String) ?? "") ?? 0)
                    let yr = (b["year"]?["value"] as? String).map { String($0.prefix(4)) }
                    let prev = MetaPreview(
                        id: imdb,
                        type: isSer ? "series" : "movie",
                        name: label,
                        poster: "https://images.metahub.space/poster/medium/\(imdb)/img",
                        background: "https://images.metahub.space/background/medium/\(imdb)/img",
                        description: nil,
                        releaseInfo: yr,
                        imdbRating: nil,
                        genres: nil
                    )
                    let cr = PersonCredit(preview: prev, roleFr: dur > 0 ? "Réalisateur • \(dur) min" : "Réalisateur", year: yr, runtimeMinutes: dur)
                    if isSer { dirSeries.append(cr) }
                    else if isSh || (dur >= 1 && dur < 30) { shortFilms.append(cr) }
                    else if dur >= 30 && dur < 60 { mediumFilms.append(cr) }
                    else { features.append(cr) }
                }
                for (sqid, sagaLbl, srcTitle) in wdSagas.prefix(4) {
                    let sSp = """
                    SELECT DISTINCT ?imdb ?itemLabel ?year WHERE {
                      ?item wdt:P179 wd:\(sqid) .
                      ?item wdt:P345 ?imdb .
                      FILTER(STRSTARTS(?imdb, "tt"))
                      OPTIONAL { ?item wdt:P577 ?d . BIND(YEAR(?d) AS ?year) }
                      SERVICE wikibase:label { bd:serviceParam wikibase:language "fr,en". }
                    } ORDER BY ASC(?year) LIMIT 25
                    """
                    let sEnc = sSp.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
                    if let sTxt = await fetchRawString("https://query.wikidata.org/sparql?format=json&query=\(sEnc)", headers: ["Accept": "application/sparql-results+json"]),
                       let data = sTxt.data(using: .utf8),
                       let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let res = root["results"] as? [String: Any],
                       let bs = res["bindings"] as? [[String: [String: Any]]] {
                        var sItems: [PersonCredit] = []
                        var sSeen = Set<String>()
                        for b in bs {
                            guard let imdb = b["imdb"]?["value"] as? String,
                                  !seenIds.contains(imdb), sSeen.insert(imdb).inserted,
                                  let lbl = b["itemLabel"]?["value"] as? String,
                                  lbl.range(of: #"^Q\d+$"#, options: .regularExpression) == nil else { continue }
                            let yr = (b["year"]?["value"] as? String).map { String($0.prefix(4)) }
                            let prev = MetaPreview(
                                id: imdb,
                                type: "movie",
                                name: lbl,
                                poster: "https://images.metahub.space/poster/medium/\(imdb)/img",
                                background: "https://images.metahub.space/background/medium/\(imdb)/img",
                                description: nil,
                                releaseInfo: yr,
                                imdbRating: nil,
                                genres: nil
                            )
                            sItems.append(PersonCredit(preview: prev, roleFr: sagaLbl, year: yr))
                        }
                        if !sItems.isEmpty {
                            sagaSuggestions.append(DirectorSagaSuggestion(sagaName: sagaLbl, sourceWorkTitle: srcTitle, items: sItems))
                        }
                    }
                }
                features = sortByYearDesc(features)
                mediumFilms = sortByYearDesc(mediumFilms)
                shortFilms = sortByYearDesc(shortFilms)
                dirSeries = sortByYearDesc(dirSeries)
                credits = features + mediumFilms + shortFilms + dirSeries
            } else if let qid, qid.hasPrefix("Q") {
                let sparql = """
                SELECT DISTINCT ?imdb ?itemLabel ?year ?isSeries ?role WHERE {
                  { ?item wdt:P161 wd:\(qid) . BIND("Acteur" AS ?role) }
                  UNION { ?item wdt:P57 wd:\(qid) . BIND("Réalisateur" AS ?role) }
                  UNION { ?item wdt:P725 wd:\(qid) . BIND("Doubleur / Voix" AS ?role) }
                  UNION { ?item wdt:P58 wd:\(qid) . BIND("Scénariste" AS ?role) }
                  ?item wdt:P345 ?imdb .
                  FILTER(STRSTARTS(?imdb, "tt"))
                  OPTIONAL { ?item wdt:P577 ?d . BIND(YEAR(?d) AS ?year) }
                  OPTIONAL { ?item wdt:P31 ?t . FILTER(?t IN (wd:Q5398426, wd:Q581714, wd:Q63952888, wd:Q1107)) . BIND("1" AS ?isSeries) }
                  SERVICE wikibase:label { bd:serviceParam wikibase:language "fr,en". }
                } ORDER BY DESC(?year) LIMIT 150
                """
                let spEnc = sparql.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
                if let spTxt = await fetchRawString("https://query.wikidata.org/sparql?format=json&query=\(spEnc)", headers: ["Accept": "application/sparql-results+json"]),
                   let data = spTxt.data(using: .utf8),
                   let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let res = root["results"] as? [String: Any],
                   let bindings = res["bindings"] as? [[String: [String: Any]]] {
                    for b in bindings {
                        guard let imdb = b["imdb"]?["value"] as? String,
                              let label = b["itemLabel"]?["value"] as? String else { continue }
                        if label.range(of: #"^Q\d+$"#, options: .regularExpression) != nil { continue }
                        guard seenIds.insert(imdb).inserted else { continue }
                        let isSer = (b["isSeries"]?["value"] as? String) == "1"
                        let yr = (b["year"]?["value"] as? String).map { String($0.prefix(4)) }
                        let role = (b["role"]?["value"] as? String) ?? professionFr
                        let prev = MetaPreview(
                            id: imdb,
                            type: isSer ? "series" : "movie",
                            name: label,
                            poster: "https://images.metahub.space/poster/medium/\(imdb)/img",
                            background: "https://images.metahub.space/background/medium/\(imdb)/img",
                            description: nil,
                            releaseInfo: yr,
                            imdbRating: nil,
                            genres: nil
                        )
                        credits.append(PersonCredit(preview: prev, roleFr: role, year: yr))
                    }
                }
            }
        }

        // Secours TVMaze pour séries (profils non-réalisateurs)
        if !isDirectorProfile && credits.count < 6 {
            let enc = person.name.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
            if let sTxt = await fetchRawString("https://api.tvmaze.com/search/people?q=\(enc)"),
               let sd = sTxt.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: sd) as? [[String: Any]],
               let tvPid = (arr.first?["person"] as? [String: Any])?["id"] as? Int, tvPid > 0,
               let cTxt = await fetchRawString("https://api.tvmaze.com/people/\(tvPid)/castcredits?embed=show"),
               let cd = cTxt.data(using: .utf8),
               let cArr = try? JSONSerialization.jsonObject(with: cd) as? [[String: Any]] {
                for row in cArr.prefix(25) {
                    guard let emb = row["_embedded"] as? [String: Any],
                          let show = emb["show"] as? [String: Any],
                          let imdb = (show["externals"] as? [String: Any])?["imdb"] as? String,
                          imdb.hasPrefix("tt"),
                          seenIds.insert(imdb).inserted else { continue }
                    let title = (show["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let poster = (show["image"] as? [String: Any])?["medium"] as? String ?? "https://images.metahub.space/poster/medium/\(imdb)/img"
                    let yr = (show["premiered"] as? String).flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
                    let prev = MetaPreview(id: imdb, type: "series", name: title, poster: poster, background: nil, description: nil, releaseInfo: yr, imdbRating: nil, genres: nil)
                    credits.append(PersonCredit(preview: prev, roleFr: "Série TV", year: yr))
                }
            }
        }

        let buckets: DirectorFilmographyBuckets? = (isDirectorProfile && (!features.isEmpty || !mediumFilms.isEmpty || !shortFilms.isEmpty || !dirSeries.isEmpty || !sagaSuggestions.isEmpty))
            ? DirectorFilmographyBuckets(features: features, mediums: mediumFilms, shorts: shortFilms, series: dirSeries, sagas: sagaSuggestions)
            : nil

        return PersonProfile(
            name: name,
            photoUrl: photo,
            professionFr: professionFr,
            birthInfoFr: birthInfoFr,
            biographyFr: bioFr,
            filmography: credits,
            directorBuckets: buckets
        )
    }

    // ==================== MOTEUR SAGA / FRANCHISE (DATES DE SORTIE + ORDRE SCÉNARISTIQUE) ====================
    struct SagaEntry: Identifiable, Hashable {
        let id: String
        let type: String
        let name: String
        let releaseDate: String
        let storyOrder: Double
        let storyNote: String
        let poster: String?
        let background: String?

        init(id: String, type: String, name: String, releaseDate: String, storyOrder: Double, storyNote: String = "", poster: String? = nil, background: String? = nil) {
            self.id = id
            self.type = type
            self.name = name
            self.releaseDate = releaseDate
            self.storyOrder = storyOrder
            self.storyNote = storyNote
            self.poster = poster
            self.background = background
        }

        func toPreview(releaseDisplayOverride: String? = nil) -> MetaPreview {
            MetaPreview(
                id: id,
                type: type,
                name: name,
                poster: poster ?? "https://images.metahub.space/poster/medium/\(id)/img",
                background: background ?? "https://images.metahub.space/background/medium/\(id)/img",
                description: nil,
                releaseInfo: releaseDisplayOverride ?? (releaseDate.isEmpty ? nil : releaseDate),
                imdbRating: nil,
                genres: nil
            )
        }
    }

    struct SagaResult: Hashable {
        let id: String
        let name: String
        let hasStoryOrder: Bool
        let items: [SagaEntry]
    }

    private static let curatedSagaDb: [SagaResult] = [
        SagaResult(id: "spiderman", name: "Spider-Man", hasStoryOrder: true, items: [
            SagaEntry(id: "tt0145487", type: "movie", name: "Spider-Man", releaseDate: "2002-06-12", storyOrder: 1, storyNote: "Tobey #1"),
            SagaEntry(id: "tt0316654", type: "movie", name: "Spider-Man 2", releaseDate: "2004-07-14", storyOrder: 2, storyNote: "Tobey #2"),
            SagaEntry(id: "tt0413300", type: "movie", name: "Spider-Man 3", releaseDate: "2007-05-01", storyOrder: 3, storyNote: "Tobey #3"),
            SagaEntry(id: "tt0948470", type: "movie", name: "The Amazing Spider-Man", releaseDate: "2012-07-04", storyOrder: 4, storyNote: "Andrew #1"),
            SagaEntry(id: "tt1872181", type: "movie", name: "The Amazing Spider-Man : Le Destin d'un héros", releaseDate: "2014-04-30", storyOrder: 5, storyNote: "Andrew #2"),
            SagaEntry(id: "tt2250912", type: "movie", name: "Spider-Man: Homecoming", releaseDate: "2017-07-12", storyOrder: 6, storyNote: "Tom #1"),
            SagaEntry(id: "tt4633694", type: "movie", name: "Spider-Man: New Generation", releaseDate: "2018-12-12", storyOrder: 9, storyNote: "Spider-Verse #1"),
            SagaEntry(id: "tt6320628", type: "movie", name: "Spider-Man: Far From Home", releaseDate: "2019-07-03", storyOrder: 7, storyNote: "Tom #2"),
            SagaEntry(id: "tt10872600", type: "movie", name: "Spider-Man: No Way Home", releaseDate: "2021-12-15", storyOrder: 8, storyNote: "Tom #3 (Multivers)"),
            SagaEntry(id: "tt9362722", type: "movie", name: "Spider-Man: Across the Spider-Verse", releaseDate: "2023-05-31", storyOrder: 10, storyNote: "Spider-Verse #2")
        ]),
        SagaResult(id: "starwars", name: "Star Wars", hasStoryOrder: true, items: [
            SagaEntry(id: "tt0076759", type: "movie", name: "Star Wars : Épisode IV — Un nouvel espoir", releaseDate: "1977-10-19", storyOrder: 6, storyNote: "Épisode IV"),
            SagaEntry(id: "tt0080684", type: "movie", name: "Star Wars : Épisode V — L'Empire contre-attaque", releaseDate: "1980-08-20", storyOrder: 7, storyNote: "Épisode V"),
            SagaEntry(id: "tt0086190", type: "movie", name: "Star Wars : Épisode VI — Le Retour du Jedi", releaseDate: "1983-10-19", storyOrder: 8, storyNote: "Épisode VI"),
            SagaEntry(id: "tt0120915", type: "movie", name: "Star Wars : Épisode I — La Menace fantôme", releaseDate: "1999-10-13", storyOrder: 1, storyNote: "Épisode I"),
            SagaEntry(id: "tt0121765", type: "movie", name: "Star Wars : Épisode II — L'Attaque des clones", releaseDate: "2002-05-17", storyOrder: 2, storyNote: "Épisode II"),
            SagaEntry(id: "tt0121766", type: "movie", name: "Star Wars : Épisode III — La Revanche des Sith", releaseDate: "2005-05-18", storyOrder: 3, storyNote: "Épisode III"),
            SagaEntry(id: "tt2488496", type: "movie", name: "Star Wars : Épisode VII — Le Réveil de la Force", releaseDate: "2015-12-16", storyOrder: 9, storyNote: "Épisode VII"),
            SagaEntry(id: "tt3748528", type: "movie", name: "Rogue One: A Star Wars Story", releaseDate: "2016-12-14", storyOrder: 5, storyNote: "Avant Ép. IV"),
            SagaEntry(id: "tt2527336", type: "movie", name: "Star Wars : Épisode VIII — Les Derniers Jedi", releaseDate: "2017-12-13", storyOrder: 10, storyNote: "Épisode VIII"),
            SagaEntry(id: "tt3778644", type: "movie", name: "Solo: A Star Wars Story", releaseDate: "2018-05-23", storyOrder: 4, storyNote: "Entre Ép. III & IV"),
            SagaEntry(id: "tt2527338", type: "movie", name: "Star Wars : Épisode IX — L'Ascension de Skywalker", releaseDate: "2019-12-18", storyOrder: 11, storyNote: "Épisode IX")
        ]),
        SagaResult(id: "middleearth", name: "Terre du Milieu (SdA & Le Hobbit)", hasStoryOrder: true, items: [
            SagaEntry(id: "tt0120737", type: "movie", name: "Le Seigneur des anneaux : La Communauté de l'anneau", releaseDate: "2001-12-19", storyOrder: 4, storyNote: "Tiers Âge 3018"),
            SagaEntry(id: "tt0167261", type: "movie", name: "Le Seigneur des anneaux : Les Deux Tours", releaseDate: "2002-12-18", storyOrder: 5, storyNote: "Tiers Âge 3019"),
            SagaEntry(id: "tt0167260", type: "movie", name: "Le Seigneur des anneaux : Le Retour du roi", releaseDate: "2003-12-17", storyOrder: 6, storyNote: "Tiers Âge 3019"),
            SagaEntry(id: "tt0903624", type: "movie", name: "Le Hobbit : Un voyage inattendu", releaseDate: "2012-12-12", storyOrder: 1, storyNote: "60 ans avant"),
            SagaEntry(id: "tt1170358", type: "movie", name: "Le Hobbit : La Désolation de Smaug", releaseDate: "2013-12-11", storyOrder: 2, storyNote: "Hobbit #2"),
            SagaEntry(id: "tt2310332", type: "movie", name: "Le Hobbit : La Bataille des Cinq Armées", releaseDate: "2014-12-10", storyOrder: 3, storyNote: "Hobbit #3")
        ]),
        SagaResult(id: "harrypotter", name: "Harry Potter & Animaux Fantastiques", hasStoryOrder: true, items: [
            SagaEntry(id: "tt0241527", type: "movie", name: "Harry Potter à l'école des sorciers", releaseDate: "2001-12-05", storyOrder: 4, storyNote: "Année 1"),
            SagaEntry(id: "tt0295297", type: "movie", name: "Harry Potter et la Chambre des secrets", releaseDate: "2002-12-04", storyOrder: 5, storyNote: "Année 2"),
            SagaEntry(id: "tt0304141", type: "movie", name: "Harry Potter et le Prisonnier d'Azkaban", releaseDate: "2004-06-02", storyOrder: 6, storyNote: "Année 3"),
            SagaEntry(id: "tt0330373", type: "movie", name: "Harry Potter et la Coupe de feu", releaseDate: "2005-11-30", storyOrder: 7, storyNote: "Année 4"),
            SagaEntry(id: "tt0373889", type: "movie", name: "Harry Potter et l'Ordre du Phénix", releaseDate: "2007-07-11", storyOrder: 8, storyNote: "Année 5"),
            SagaEntry(id: "tt0417741", type: "movie", name: "Harry Potter et le Prince de sang-mêlé", releaseDate: "2009-07-15", storyOrder: 9, storyNote: "Année 6"),
            SagaEntry(id: "tt0926084", type: "movie", name: "Harry Potter et les Reliques de la Mort : P1", releaseDate: "2010-11-24", storyOrder: 10, storyNote: "Année 7 (P1)"),
            SagaEntry(id: "tt1201607", type: "movie", name: "Harry Potter et les Reliques de la Mort : P2", releaseDate: "2011-07-13", storyOrder: 11, storyNote: "Année 7 (P2)"),
            SagaEntry(id: "tt3183660", type: "movie", name: "Les Animaux fantastiques", releaseDate: "2016-11-16", storyOrder: 1, storyNote: "1926"),
            SagaEntry(id: "tt4123430", type: "movie", name: "Les Animaux fantastiques : Les Crimes de Grindelwald", releaseDate: "2018-11-14", storyOrder: 2, storyNote: "1927"),
            SagaEntry(id: "tt4123432", type: "movie", name: "Les Animaux fantastiques : Les Secrets de Dumbledore", releaseDate: "2022-04-13", storyOrder: 3, storyNote: "1932")
        ]),
        SagaResult(id: "fastfurious", name: "Fast & Furious", hasStoryOrder: true, items: [
            SagaEntry(id: "tt0232500", type: "movie", name: "Fast & Furious", releaseDate: "2001-09-26", storyOrder: 1),
            SagaEntry(id: "tt0322259", type: "movie", name: "2 Fast 2 Furious", releaseDate: "2003-06-18", storyOrder: 2),
            SagaEntry(id: "tt0463985", type: "movie", name: "Fast & Furious: Tokyo Drift", releaseDate: "2006-07-19", storyOrder: 6, storyNote: "Après F&F 6"),
            SagaEntry(id: "tt1013752", type: "movie", name: "Fast & Furious 4", releaseDate: "2009-04-08", storyOrder: 3),
            SagaEntry(id: "tt1596343", type: "movie", name: "Fast & Furious 5", releaseDate: "2011-05-04", storyOrder: 4),
            SagaEntry(id: "tt1905041", type: "movie", name: "Fast & Furious 6", releaseDate: "2013-05-22", storyOrder: 5),
            SagaEntry(id: "tt2820852", type: "movie", name: "Fast & Furious 7", releaseDate: "2015-04-01", storyOrder: 7),
            SagaEntry(id: "tt4630562", type: "movie", name: "Fast & Furious 8", releaseDate: "2017-04-12", storyOrder: 8),
            SagaEntry(id: "tt6806448", type: "movie", name: "Fast & Furious: Hobbs & Shaw", releaseDate: "2019-08-07", storyOrder: 9),
            SagaEntry(id: "tt5433138", type: "movie", name: "Fast & Furious 9", releaseDate: "2021-07-14", storyOrder: 10),
            SagaEntry(id: "tt5433140", type: "movie", name: "Fast X", releaseDate: "2023-05-17", storyOrder: 11)
        ]),
        SagaResult(id: "conjuring", name: "Univers Conjuring", hasStoryOrder: true, items: [
            SagaEntry(id: "tt1457767", type: "movie", name: "Conjuring : Les Dossiers Warren", releaseDate: "2013-08-21", storyOrder: 5, storyNote: "1971"),
            SagaEntry(id: "tt3322940", type: "movie", name: "Annabelle", releaseDate: "2014-10-08", storyOrder: 4, storyNote: "1967"),
            SagaEntry(id: "tt3065204", type: "movie", name: "Conjuring 2 : Le Cas Enfield", releaseDate: "2016-06-29", storyOrder: 8, storyNote: "1977"),
            SagaEntry(id: "tt5140878", type: "movie", name: "Annabelle 2 : La Création du mal", releaseDate: "2017-08-09", storyOrder: 2, storyNote: "1955"),
            SagaEntry(id: "tt5814060", type: "movie", name: "La Nonne", releaseDate: "2018-09-19", storyOrder: 1, storyNote: "1952"),
            SagaEntry(id: "tt4913966", type: "movie", name: "La Malédiction de la dame blanche", releaseDate: "2019-04-17", storyOrder: 7, storyNote: "1973"),
            SagaEntry(id: "tt8350360", type: "movie", name: "Annabelle : La Maison du mal", releaseDate: "2019-07-10", storyOrder: 6, storyNote: "1972"),
            SagaEntry(id: "tt7069210", type: "movie", name: "Conjuring : Sous l'emprise du diable", releaseDate: "2021-06-09", storyOrder: 9, storyNote: "1981"),
            SagaEntry(id: "tt10160976", type: "movie", name: "La Nonne 2", releaseDate: "2023-09-13", storyOrder: 3, storyNote: "1956")
        ]),
        SagaResult(id: "alien", name: "Alien", hasStoryOrder: true, items: [
            SagaEntry(id: "tt0078748", type: "movie", name: "Alien, le huitième passager", releaseDate: "1979-09-12", storyOrder: 3, storyNote: "2122"),
            SagaEntry(id: "tt0090605", type: "movie", name: "Aliens, le retour", releaseDate: "1986-10-08", storyOrder: 5, storyNote: "2179"),
            SagaEntry(id: "tt0103644", type: "movie", name: "Alien 3", releaseDate: "1992-08-26", storyOrder: 6, storyNote: "2179"),
            SagaEntry(id: "tt0118583", type: "movie", name: "Alien, la résurrection", releaseDate: "1997-11-12", storyOrder: 7, storyNote: "2381"),
            SagaEntry(id: "tt1446714", type: "movie", name: "Prometheus", releaseDate: "2012-05-30", storyOrder: 1, storyNote: "2093"),
            SagaEntry(id: "tt2316204", type: "movie", name: "Alien: Covenant", releaseDate: "2017-05-10", storyOrder: 2, storyNote: "2104"),
            SagaEntry(id: "tt18412256", type: "movie", name: "Alien: Romulus", releaseDate: "2024-08-14", storyOrder: 4, storyNote: "2142")
        ]),
        SagaResult(id: "indianajones", name: "Indiana Jones", hasStoryOrder: true, items: [
            SagaEntry(id: "tt0082971", type: "movie", name: "Les Aventuriers de l'arche perdue", releaseDate: "1981-09-16", storyOrder: 2, storyNote: "1936"),
            SagaEntry(id: "tt0087469", type: "movie", name: "Indiana Jones et le Temple maudit", releaseDate: "1984-09-12", storyOrder: 1, storyNote: "1935"),
            SagaEntry(id: "tt0097576", type: "movie", name: "Indiana Jones et la Dernière Croisade", releaseDate: "1989-10-18", storyOrder: 3, storyNote: "1938"),
            SagaEntry(id: "tt0367882", type: "movie", name: "Indiana Jones et le Royaume du crâne de cristal", releaseDate: "2008-05-21", storyOrder: 4, storyNote: "1957"),
            SagaEntry(id: "tt1462764", type: "movie", name: "Indiana Jones et le Cadran de la destinée", releaseDate: "2023-06-28", storyOrder: 5, storyNote: "1969")
        ]),
        SagaResult(id: "xmen", name: "X-Men & Deadpool", hasStoryOrder: true, items: [
            SagaEntry(id: "tt0120903", type: "movie", name: "X-Men", releaseDate: "2000-08-16", storyOrder: 6),
            SagaEntry(id: "tt0290334", type: "movie", name: "X-Men 2", releaseDate: "2003-04-30", storyOrder: 7),
            SagaEntry(id: "tt0376994", type: "movie", name: "X-Men : L'Affrontement final", releaseDate: "2006-05-24", storyOrder: 8),
            SagaEntry(id: "tt0458525", type: "movie", name: "X-Men Origins: Wolverine", releaseDate: "2009-04-29", storyOrder: 3),
            SagaEntry(id: "tt1270798", type: "movie", name: "X-Men : Le Commencement", releaseDate: "2011-06-01", storyOrder: 1, storyNote: "1962"),
            SagaEntry(id: "tt1430132", type: "movie", name: "Wolverine : Le Combat de l'immortel", releaseDate: "2013-07-24", storyOrder: 9),
            SagaEntry(id: "tt1877832", type: "movie", name: "X-Men: Days of Future Past", releaseDate: "2014-05-21", storyOrder: 2, storyNote: "1973"),
            SagaEntry(id: "tt1431045", type: "movie", name: "Deadpool", releaseDate: "2016-02-10", storyOrder: 10),
            SagaEntry(id: "tt3385516", type: "movie", name: "X-Men: Apocalypse", releaseDate: "2016-05-18", storyOrder: 4, storyNote: "1983"),
            SagaEntry(id: "tt3315342", type: "movie", name: "Logan", releaseDate: "2017-03-01", storyOrder: 12, storyNote: "2029"),
            SagaEntry(id: "tt5463162", type: "movie", name: "Deadpool 2", releaseDate: "2018-05-16", storyOrder: 11),
            SagaEntry(id: "tt6565702", type: "movie", name: "X-Men: Dark Phoenix", releaseDate: "2019-06-05", storyOrder: 5, storyNote: "1992"),
            SagaEntry(id: "tt6263850", type: "movie", name: "Deadpool & Wolverine", releaseDate: "2024-07-24", storyOrder: 13)
        ]),
        SagaResult(id: "rocky", name: "Rocky & Creed", hasStoryOrder: false, items: [
            SagaEntry(id: "tt0075148", type: "movie", name: "Rocky", releaseDate: "1976-12-03", storyOrder: 1),
            SagaEntry(id: "tt0079817", type: "movie", name: "Rocky II", releaseDate: "1979-06-15", storyOrder: 2),
            SagaEntry(id: "tt0084602", type: "movie", name: "Rocky III", releaseDate: "1982-05-28", storyOrder: 3),
            SagaEntry(id: "tt0089927", type: "movie", name: "Rocky IV", releaseDate: "1985-11-27", storyOrder: 4),
            SagaEntry(id: "tt0100507", type: "movie", name: "Rocky V", releaseDate: "1990-11-16", storyOrder: 5),
            SagaEntry(id: "tt0479143", type: "movie", name: "Rocky Balboa", releaseDate: "2006-12-20", storyOrder: 6),
            SagaEntry(id: "tt3076658", type: "movie", name: "Creed", releaseDate: "2015-11-25", storyOrder: 7),
            SagaEntry(id: "tt6343314", type: "movie", name: "Creed II", releaseDate: "2018-11-21", storyOrder: 8),
            SagaEntry(id: "tt11145118", type: "movie", name: "Creed III", releaseDate: "2023-03-01", storyOrder: 9)
        ]),
        SagaResult(id: "saw", name: "Saw", hasStoryOrder: true, items: [
            SagaEntry(id: "tt0387564", type: "movie", name: "Saw", releaseDate: "2004-10-29", storyOrder: 1),
            SagaEntry(id: "tt0432348", type: "movie", name: "Saw II", releaseDate: "2005-10-28", storyOrder: 3),
            SagaEntry(id: "tt0489270", type: "movie", name: "Saw III", releaseDate: "2006-10-27", storyOrder: 4),
            SagaEntry(id: "tt0890870", type: "movie", name: "Saw IV", releaseDate: "2007-10-26", storyOrder: 5),
            SagaEntry(id: "tt1132626", type: "movie", name: "Saw V", releaseDate: "2008-10-24", storyOrder: 6),
            SagaEntry(id: "tt1233227", type: "movie", name: "Saw VI", releaseDate: "2009-10-23", storyOrder: 7),
            SagaEntry(id: "tt1477076", type: "movie", name: "Saw 3D", releaseDate: "2010-10-29", storyOrder: 8),
            SagaEntry(id: "tt3348730", type: "movie", name: "Jigsaw", releaseDate: "2017-10-27", storyOrder: 9),
            SagaEntry(id: "tt10342730", type: "movie", name: "Spirale", releaseDate: "2021-05-14", storyOrder: 10),
            SagaEntry(id: "tt21807222", type: "movie", name: "Saw X", releaseDate: "2023-09-29", storyOrder: 2, storyNote: "Entre Saw 1 & 2")
        ]),
        SagaResult(id: "batman", name: "Batman (Dark Knight & Films)", hasStoryOrder: false, items: [
            SagaEntry(id: "tt0096895", type: "movie", name: "Batman", releaseDate: "1989-06-23", storyOrder: 1),
            SagaEntry(id: "tt0103776", type: "movie", name: "Batman : Le Défi", releaseDate: "1992-06-19", storyOrder: 2),
            SagaEntry(id: "tt0372784", type: "movie", name: "Batman Begins", releaseDate: "2005-06-15", storyOrder: 3),
            SagaEntry(id: "tt0468569", type: "movie", name: "The Dark Knight", releaseDate: "2008-07-18", storyOrder: 4),
            SagaEntry(id: "tt1345836", type: "movie", name: "The Dark Knight Rises", releaseDate: "2012-07-20", storyOrder: 5),
            SagaEntry(id: "tt1877830", type: "movie", name: "The Batman", releaseDate: "2022-03-02", storyOrder: 6)
        ]),
        SagaResult(id: "avengers", name: "Marvel Avengers", hasStoryOrder: true, items: [
            SagaEntry(id: "tt0371746", type: "movie", name: "Iron Man", releaseDate: "2008-04-30", storyOrder: 3),
            SagaEntry(id: "tt0458339", type: "movie", name: "Captain America: First Avenger", releaseDate: "2011-08-17", storyOrder: 1, storyNote: "1943"),
            SagaEntry(id: "tt0848228", type: "movie", name: "Avengers", releaseDate: "2012-04-25", storyOrder: 4),
            SagaEntry(id: "tt2395427", type: "movie", name: "Avengers : L'Ère d'Ultron", releaseDate: "2015-04-22", storyOrder: 5),
            SagaEntry(id: "tt3498820", type: "movie", name: "Captain America: Civil War", releaseDate: "2016-04-27", storyOrder: 6),
            SagaEntry(id: "tt4154756", type: "movie", name: "Avengers: Infinity War", releaseDate: "2018-04-25", storyOrder: 7),
            SagaEntry(id: "tt4154664", type: "movie", name: "Captain Marvel", releaseDate: "2019-03-06", storyOrder: 2, storyNote: "1995"),
            SagaEntry(id: "tt4154796", type: "movie", name: "Avengers: Endgame", releaseDate: "2019-04-24", storyOrder: 8)
        ]),
        SagaResult(id: "matrix", name: "Matrix", hasStoryOrder: false, items: [
            SagaEntry(id: "tt0133093", type: "movie", name: "Matrix", releaseDate: "1999-06-23", storyOrder: 1),
            SagaEntry(id: "tt0234215", type: "movie", name: "Matrix Reloaded", releaseDate: "2003-05-16", storyOrder: 2),
            SagaEntry(id: "tt0242653", type: "movie", name: "Matrix Revolutions", releaseDate: "2003-11-05", storyOrder: 3),
            SagaEntry(id: "tt10838180", type: "movie", name: "Matrix Resurrections", releaseDate: "2021-12-22", storyOrder: 4)
        ]),
        SagaResult(id: "pirates", name: "Pirates des Caraïbes", hasStoryOrder: false, items: [
            SagaEntry(id: "tt0325980", type: "movie", name: "Pirates des Caraïbes : La Malédiction du Black Pearl", releaseDate: "2003-08-13", storyOrder: 1),
            SagaEntry(id: "tt0383574", type: "movie", name: "Pirates des Caraïbes : Le Secret du coffre maudit", releaseDate: "2006-08-02", storyOrder: 2),
            SagaEntry(id: "tt0449088", type: "movie", name: "Pirates des Caraïbes : Jusqu'au bout du monde", releaseDate: "2007-05-23", storyOrder: 3),
            SagaEntry(id: "tt1298650", type: "movie", name: "Pirates des Caraïbes : La Fontaine de jouvence", releaseDate: "2011-05-18", storyOrder: 4),
            SagaEntry(id: "tt1790809", type: "movie", name: "Pirates des Caraïbes : La Vengeance de Salazar", releaseDate: "2017-05-24", storyOrder: 5)
        ]),
        SagaResult(id: "jurassic", name: "Jurassic Park & Jurassic World", hasStoryOrder: false, items: [
            SagaEntry(id: "tt0107290", type: "movie", name: "Jurassic Park", releaseDate: "1993-10-20", storyOrder: 1),
            SagaEntry(id: "tt0119567", type: "movie", name: "Le Monde perdu : Jurassic Park", releaseDate: "1997-10-22", storyOrder: 2),
            SagaEntry(id: "tt0163025", type: "movie", name: "Jurassic Park III", releaseDate: "2001-08-08", storyOrder: 3),
            SagaEntry(id: "tt0369610", type: "movie", name: "Jurassic World", releaseDate: "2015-06-10", storyOrder: 4),
            SagaEntry(id: "tt4881806", type: "movie", name: "Jurassic World: Fallen Kingdom", releaseDate: "2018-06-06", storyOrder: 5),
            SagaEntry(id: "tt8041270", type: "movie", name: "Jurassic World : Le Monde d'après", releaseDate: "2022-06-08", storyOrder: 6)
        ]),
        SagaResult(id: "bttf", name: "Retour vers le futur", hasStoryOrder: false, items: [
            SagaEntry(id: "tt0088763", type: "movie", name: "Retour vers le futur", releaseDate: "1985-10-30", storyOrder: 1),
            SagaEntry(id: "tt0096874", type: "movie", name: "Retour vers le futur II", releaseDate: "1989-12-20", storyOrder: 2),
            SagaEntry(id: "tt0099088", type: "movie", name: "Retour vers le futur III", releaseDate: "1990-07-18", storyOrder: 3)
        ]),
        SagaResult(id: "godfather", name: "Le Parrain", hasStoryOrder: false, items: [
            SagaEntry(id: "tt0068646", type: "movie", name: "Le Parrain", releaseDate: "1972-10-18", storyOrder: 1),
            SagaEntry(id: "tt0071562", type: "movie", name: "Le Parrain, 2e partie", releaseDate: "1974-12-20", storyOrder: 2),
            SagaEntry(id: "tt0099674", type: "movie", name: "Le Parrain, 3e partie", releaseDate: "1990-12-25", storyOrder: 3)
        ]),
        SagaResult(id: "johnwick", name: "John Wick", hasStoryOrder: false, items: [
            SagaEntry(id: "tt2911666", type: "movie", name: "John Wick", releaseDate: "2014-10-29", storyOrder: 1),
            SagaEntry(id: "tt4425200", type: "movie", name: "John Wick 2", releaseDate: "2017-02-22", storyOrder: 2),
            SagaEntry(id: "tt6146586", type: "movie", name: "John Wick: Parabellum", releaseDate: "2019-05-22", storyOrder: 3),
            SagaEntry(id: "tt10366206", type: "movie", name: "John Wick : Chapitre 4", releaseDate: "2023-03-22", storyOrder: 4)
        ]),
        SagaResult(id: "missionimpossible", name: "Mission: Impossible", hasStoryOrder: false, items: [
            SagaEntry(id: "tt0117060", type: "movie", name: "Mission: Impossible", releaseDate: "1996-10-23", storyOrder: 1),
            SagaEntry(id: "tt0120755", type: "movie", name: "Mission: Impossible 2", releaseDate: "2000-07-26", storyOrder: 2),
            SagaEntry(id: "tt0317919", type: "movie", name: "Mission: Impossible 3", releaseDate: "2006-05-03", storyOrder: 3),
            SagaEntry(id: "tt1229238", type: "movie", name: "Mission: Impossible — Protocole Fantôme", releaseDate: "2011-12-14", storyOrder: 4),
            SagaEntry(id: "tt2381249", type: "movie", name: "Mission: Impossible — Rogue Nation", releaseDate: "2015-08-12", storyOrder: 5),
            SagaEntry(id: "tt4912910", type: "movie", name: "Mission: Impossible — Fallout", releaseDate: "2018-08-01", storyOrder: 6),
            SagaEntry(id: "tt9603212", type: "movie", name: "Mission: Impossible — Dead Reckoning", releaseDate: "2023-07-12", storyOrder: 7)
        ]),
        SagaResult(id: "terminator", name: "Terminator", hasStoryOrder: false, items: [
            SagaEntry(id: "tt0088247", type: "movie", name: "Terminator", releaseDate: "1984-10-26", storyOrder: 1),
            SagaEntry(id: "tt0103064", type: "movie", name: "Terminator 2", releaseDate: "1991-07-03", storyOrder: 2),
            SagaEntry(id: "tt0181852", type: "movie", name: "Terminator 3", releaseDate: "2003-07-02", storyOrder: 3),
            SagaEntry(id: "tt0438488", type: "movie", name: "Terminator Renaissance", releaseDate: "2009-05-21", storyOrder: 4),
            SagaEntry(id: "tt1340138", type: "movie", name: "Terminator Genisys", releaseDate: "2015-07-01", storyOrder: 5),
            SagaEntry(id: "tt6450804", type: "movie", name: "Terminator: Dark Fate", releaseDate: "2019-10-23", storyOrder: 6)
        ]),
        SagaResult(id: "scream", name: "Scream", hasStoryOrder: false, items: [
            SagaEntry(id: "tt0117571", type: "movie", name: "Scream", releaseDate: "1996-12-20", storyOrder: 1),
            SagaEntry(id: "tt0120082", type: "movie", name: "Scream 2", releaseDate: "1997-12-12", storyOrder: 2),
            SagaEntry(id: "tt0134084", type: "movie", name: "Scream 3", releaseDate: "2000-02-04", storyOrder: 3),
            SagaEntry(id: "tt1262416", type: "movie", name: "Scream 4", releaseDate: "2011-04-13", storyOrder: 4),
            SagaEntry(id: "tt11245972", type: "movie", name: "Scream (V)", releaseDate: "2022-01-12", storyOrder: 5),
            SagaEntry(id: "tt17663992", type: "movie", name: "Scream VI", releaseDate: "2023-03-08", storyOrder: 6)
        ]),
        SagaResult(id: "breakingbad", name: "Breaking Bad & Better Call Saul", hasStoryOrder: true, items: [
            SagaEntry(id: "tt0903747", type: "series", name: "Breaking Bad", releaseDate: "2008-01-20", storyOrder: 2, storyNote: "2008–2010"),
            SagaEntry(id: "tt3032476", type: "series", name: "Better Call Saul", releaseDate: "2015-02-08", storyOrder: 1, storyNote: "Préquelle"),
            SagaEntry(id: "tt9243946", type: "movie", name: "El Camino : Un film Breaking Bad", releaseDate: "2019-10-11", storyOrder: 3, storyNote: "Suite directe")
        ]),
        SagaResult(id: "dragonball", name: "Dragon Ball", hasStoryOrder: true, items: [
            SagaEntry(id: "tt0088509", type: "series", name: "Dragon Ball", releaseDate: "1986-02-26", storyOrder: 1, storyNote: "Enfance"),
            SagaEntry(id: "tt0214341", type: "series", name: "Dragon Ball Z", releaseDate: "1989-04-26", storyOrder: 2, storyNote: "Saiyans → Buu"),
            SagaEntry(id: "tt0139774", type: "series", name: "Dragon Ball GT", releaseDate: "1996-02-07", storyOrder: 4, storyNote: "Après Z"),
            SagaEntry(id: "tt1409055", type: "series", name: "Dragon Ball Z Kai", releaseDate: "2009-04-05", storyOrder: 2.5, storyNote: "Remasterisée"),
            SagaEntry(id: "tt4644488", type: "series", name: "Dragon Ball Super", releaseDate: "2015-07-05", storyOrder: 3, storyNote: "Avant fin Z")
        ]),
        SagaResult(id: "toystory", name: "Toy Story", hasStoryOrder: false, items: [
            SagaEntry(id: "tt0114709", type: "movie", name: "Toy Story", releaseDate: "1995-11-22", storyOrder: 1),
            SagaEntry(id: "tt0120363", type: "movie", name: "Toy Story 2", releaseDate: "1999-11-24", storyOrder: 2),
            SagaEntry(id: "tt0435761", type: "movie", name: "Toy Story 3", releaseDate: "2010-06-18", storyOrder: 3),
            SagaEntry(id: "tt1979376", type: "movie", name: "Toy Story 4", releaseDate: "2019-06-21", storyOrder: 4)
        ]),
        SagaResult(id: "shrek", name: "Shrek", hasStoryOrder: false, items: [
            SagaEntry(id: "tt0126029", type: "movie", name: "Shrek", releaseDate: "2001-05-18", storyOrder: 1),
            SagaEntry(id: "tt0298148", type: "movie", name: "Shrek 2", releaseDate: "2004-05-19", storyOrder: 2),
            SagaEntry(id: "tt0413267", type: "movie", name: "Shrek le troisième", releaseDate: "2007-05-18", storyOrder: 3),
            SagaEntry(id: "tt0892791", type: "movie", name: "Shrek 4", releaseDate: "2010-05-21", storyOrder: 4)
        ])
    ]

    static func formatSagaDateVisible(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }
        let parts = s.prefix(10).split(separator: "-")
        if parts.count == 3, parts[0].count == 4, let m = Int(parts[1]), let d = Int(parts[2]), (1...12).contains(m), (1...31).contains(d) {
            let months = ["", "janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."]
            return "\(d) \(months[m]) \(parts[0])"
        }
        if let r = s.range(of: #"\b(19|20)\d{2}\b"#, options: .regularExpression) {
            return String(s[r])
        }
        return s
    }

    static func sortSagaEntries(_ items: [SagaEntry], storyOrderMode: Bool) -> [SagaEntry] {
        func dateKey(_ e: SagaEntry) -> String {
            let r = e.releaseDate.trimmingCharacters(in: .whitespacesAndNewlines)
            if r.count >= 10, r.range(of: #"^\d{4}-\d{2}-\d{2}"#, options: .regularExpression) != nil {
                return String(r.prefix(10))
            }
            if let rng = r.range(of: #"\b(19|20)\d{2}\b"#, options: .regularExpression) {
                return "\(r[rng])-12-31"
            }
            return "9999-12-31"
        }
        if storyOrderMode {
            return items.sorted { a, b in
                if a.storyOrder != b.storyOrder { return a.storyOrder < b.storyOrder }
                return dateKey(a) < dateKey(b)
            }
        }
        return items.sorted { dateKey($0) < dateKey($1) }
    }

    func fetchSaga(for preview: MetaPreview, detail: MetaDetail?, canonicalId: String?, apiKey: String?) async -> SagaResult? {
        let idCands: [String] = [canonicalId, detail?.imdb_id, detail?.id, preview.id]
            .compactMap { $0?.split(separator: ":").first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } }
            .filter { !$0.isEmpty }
        let normName = CinephileAssistant.normTitle(detail?.name.isEmpty == false ? (detail?.name ?? preview.name) : preview.name)

        if let curated = Self.curatedSagaDb.first(where: { saga in
            saga.items.contains { entry in
                idCands.contains(entry.id.lowercased()) || (normName.count >= 4 && CinephileAssistant.normTitle(entry.name) == normName)
            }
        }) {
            return curated
        }

        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard preview.type == "movie", !key.isEmpty else { return nil }

        var tmdbId: String? = idCands.first(where: { $0.hasPrefix("tmdb:") }).map { String($0.dropFirst(5)) }
        if tmdbId == nil, let imdbId = idCands.first(where: { $0.hasPrefix("tt") }) {
            if let txt = await fetchRawString("https://api.themoviedb.org/3/find/\(imdbId)?api_key=\(key)&external_source=imdb_id&language=fr-FR"),
               let d = txt.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let arr = obj["movie_results"] as? [[String: Any]],
               let mid = arr.first?["id"] as? Int, mid > 0 {
                tmdbId = String(mid)
            }
        }
        if tmdbId == nil {
            let rawName = (detail?.name.isEmpty == false ? detail!.name : preview.name)
            if let q = rawName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let txt = await fetchRawString("https://api.themoviedb.org/3/search/movie?api_key=\(key)&language=fr-FR&query=\(q)"),
               let d = txt.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let arr = obj["results"] as? [[String: Any]],
               let mid = arr.first?["id"] as? Int, mid > 0 {
                tmdbId = String(mid)
            }
        }
        guard let tid = tmdbId,
              let detTxt = await fetchRawString("https://api.themoviedb.org/3/movie/\(tid)?api_key=\(key)&language=fr-FR"),
              let detData = detTxt.data(using: .utf8),
              let detObj = try? JSONSerialization.jsonObject(with: detData) as? [String: Any],
              let colObj = detObj["belongs_to_collection"] as? [String: Any],
              let colId = colObj["id"] as? Int, colId > 0,
              let colTxt = await fetchRawString("https://api.themoviedb.org/3/collection/\(colId)?api_key=\(key)&language=fr-FR"),
              let colData = colTxt.data(using: .utf8),
              let colJson = try? JSONSerialization.jsonObject(with: colData) as? [String: Any],
              let parts = colJson["parts"] as? [[String: Any]] else {
            return nil
        }

        var entries: [SagaEntry] = []
        for p in parts {
            guard let pid = p["id"] as? Int, pid > 0,
                  let rel = (p["release_date"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !rel.isEmpty else { continue }
            let pp = (p["poster_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w500\($0)" }
            let bp = (p["backdrop_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w1280\($0)" }
            guard pp != nil || bp != nil else { continue }
            entries.append(SagaEntry(
                id: "tmdb:\(pid)",
                type: "movie",
                name: (p["title"] as? String) ?? "Sans titre",
                releaseDate: rel,
                storyOrder: 0,
                poster: pp,
                background: bp
            ))
        }
        guard entries.count >= 2 else { return nil }
        let sorted = entries.sorted { $0.releaseDate < $1.releaseDate }.enumerated().map { idx, e in
            SagaEntry(id: e.id, type: e.type, name: e.name, releaseDate: e.releaseDate, storyOrder: Double(idx + 1), storyNote: "", poster: e.poster, background: e.background)
        }
        let rawColName = (colJson["name"] as? String) ?? (colObj["name"] as? String) ?? "Saga"
        let cleanColName = rawColName
            .replacingOccurrences(of: #"\s*-\s*Saga\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s*Collection\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return SagaResult(id: "tmdb_col_\(colId)", name: cleanColName.isEmpty ? "Saga" : cleanColName, hasStoryOrder: false, items: sorted)
    }
}
