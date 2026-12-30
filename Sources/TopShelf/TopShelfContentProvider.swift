import Foundation
import TVServices

private struct TopShelfEntry: Codable {
    let id: String
    let type: String
    let name: String
    let episodeId: String?
    let episodeTitle: String?
    let contextBadge: String
    let summary: String?
    let backdropURL: String?
    let posterURL: String?
    let localImageName: String?
    let genre: String?
    let year: String?
    let progressPercent: Int?
}

private struct TopShelfPayload: Codable {
    let profileName: String?
    let history: [TopShelfEntry]
    let featured: [TopShelfEntry]
}

private struct FallbackCatalogResponse: Decodable {
    let metas: [FallbackMeta]?
}

private struct FallbackMeta: Decodable {
    let id: String
    let type: String?
    let name: String
    let poster: String?
    let background: String?
    let description: String?
    let releaseInfo: String?
    let genres: [String]?
}

/// IMPORTANT :
/// 1) Ne JAMAIS ajouter `@objc(TopShelfContentProvider)` : Info.plist attend `TopShelf.TopShelfContentProvider`.
/// 2) Ne JAMAIS appeler `UserDefaults(suiteName:)` sur un App Group non provisionné (bloque `cfprefsd` -> écran noir).
/// 3) Sur vrai matériel Apple TV, tvOS n'autorise l'écriture/lecture partagée que dans `<AppGroup>/Library/Caches/TopShelf/`.
final class TopShelfContentProvider: TVTopShelfContentProvider {
    private let baseAppGroup = "group.com.yanis.pinceflix.tvos"
    private let cacheFileName = "topshelf_cache.json"

    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        let dir = sharedTopShelfDirectory()
        if let dir, let payload = loadCachedPayload(in: dir) {
            var entries: [TopShelfEntry] = []
            // Priorité absolue à « Reprendre » du profil principal Yanis uniquement
            entries.append(contentsOf: payload.history.prefix(6))
            let seen = Set(entries.map { "\($0.type):\($0.id)" })
            for item in payload.featured where !seen.contains("\(item.type):\(item.id)") {
                entries.append(item)
                if entries.count >= 12 { break }
            }
            let items = entries.compactMap { makeCarouselItem(from: $0, cacheDir: dir) }
            if !items.isEmpty {
                completionHandler(TVTopShelfCarouselContent(style: .details, items: items))
                return
            }
        }

        // Premier démarrage (avant ouverture de l'app) ou App Group non provisionné en sideloading :
        // lance TOUTES les sources en parallèle (< 2,6 s max) avec filet intégré instantané pour ne JAMAIS afficher « indisponible ».
        Task {
            let liveEntries = await fetchLiveFallbackFeatured()
            let chosen = liveEntries.isEmpty ? Self.curatedInstantFallbackEntries : liveEntries
            let items = chosen.compactMap { makeCarouselItem(from: $0, cacheDir: dir) }
            guard !items.isEmpty else {
                completionHandler(nil)
                return
            }
            completionHandler(TVTopShelfCarouselContent(style: .details, items: items))
        }
    }

    private func loadCachedPayload(in dir: URL) -> TopShelfPayload? {
        let fileURL = dir.appendingPathComponent(cacheFileName)
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(TopShelfPayload.self, from: data)
    }

    /// Résout `<AppGroup>/Library/Caches/TopShelf` en utilisant uniquement `FileManager.containerURL`
    /// (sans jamais toucher `UserDefaults(suiteName:)` pour éviter tout blocage `cfprefsd`).
    private func sharedTopShelfDirectory() -> URL? {
        for group in resolveCandidateAppGroups() {
            if let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
                let dir = base.appendingPathComponent("Library/Caches/TopShelf", isDirectory: true)
                return dir
            }
        }
        return nil
    }

    private func resolveCandidateAppGroups() -> [String] {
        var result: [String] = []
        func appendUnique(_ g: String?) {
            guard let clean = g?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !clean.isEmpty,
                  !result.contains(clean) else { return }
            result.append(clean)
        }

        // 1) Dériver directement `group.<mainAppBundleID>` (méthode exacte Nuvio TV, fonctionne avec atvloadly/plumesign)
        if let bid = Bundle.main.bundleIdentifier {
            let mainBid = bid.hasSuffix(".TopShelf") ? String(bid.dropLast(".TopShelf".count)) : bid
            appendUnique("group.\(mainBid)")
        }

        // 2) Lire `com.apple.security.application-groups` depuis embedded.mobileprovision si présent
        if let provURL = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let raw = try? Data(contentsOf: provURL),
           let start = raw.range(of: Data("<plist".utf8)),
           let end = raw.range(of: Data("</plist>".utf8), in: start.lowerBound..<raw.endIndex) {
            let plistData = raw[start.lowerBound..<end.upperBound]
            if let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
               let ents = plist["Entitlements"] as? [String: Any],
               let groups = ents["com.apple.security.application-groups"] as? [String] {
                for g in groups { appendUnique(g) }
            }
        }

        appendUnique(baseAppGroup)
        return result
    }

    private func makeCarouselItem(from entry: TopShelfEntry, cacheDir: URL?) -> TVTopShelfCarouselItem? {
        // Toujours exiger une image valide (locale mise en cache ou URL distante) pour ne jamais afficher de slide noir
        var resolvedImageURL: URL? = nil
        if let localName = entry.localImageName, !localName.isEmpty, let cacheDir {
            let localURL = cacheDir.appendingPathComponent(localName)
            if FileManager.default.fileExists(atPath: localURL.path) {
                resolvedImageURL = localURL
            }
        }
        if resolvedImageURL == nil {
            let imgStr = entry.backdropURL ?? entry.posterURL
            if let imgStr, let remote = URL(string: imgStr), remote.scheme?.hasPrefix("http") == true {
                resolvedImageURL = remote
            }
        }
        guard let imageURL = resolvedImageURL else { return nil }

        let identifier = "\(entry.type):\(entry.id):\(entry.episodeId ?? "main")"
        let item = TVTopShelfCarouselItem(identifier: identifier)
        item.title = entry.name
        item.contextTitle = entry.contextBadge
        item.summary = entry.summary
        item.genre = entry.genre
        item.setImageURL(imageURL, for: .screenScale1x)
        item.setImageURL(imageURL, for: .screenScale2x)

        if let playURL = makeDeepLinkURL(action: "play", entry: entry) {
            item.playAction = TVTopShelfAction(url: playURL)
        }
        if let openURL = makeDeepLinkURL(action: "open", entry: entry) {
            item.displayAction = TVTopShelfAction(url: openURL)
        }
        return item
    }

    private func makeDeepLinkURL(action: String, entry: TopShelfEntry) -> URL? {
        var comps = URLComponents()
        comps.scheme = "pinceflix"
        comps.host = action
        var query: [URLQueryItem] = [
            URLQueryItem(name: "type", value: entry.type),
            URLQueryItem(name: "id", value: entry.id),
            URLQueryItem(name: "name", value: entry.name),
            URLQueryItem(name: "profile", value: "primary")
        ]
        if let ep = entry.episodeId, !ep.isEmpty {
            query.append(URLQueryItem(name: "ep", value: ep))
        }
        if let bg = entry.backdropURL, !bg.isEmpty {
            query.append(URLQueryItem(name: "bg", value: bg))
        }
        if let poster = entry.posterURL, !poster.isEmpty {
            query.append(URLQueryItem(name: "poster", value: poster))
        }
        comps.queryItems = query
        return comps.url
    }

    private func fetchLiveFallbackFeatured() async -> [TopShelfEntry] {
        // Lance les 4 catalogues en parallèle (ElfHosted FR + Cinemeta rapide 0,15s) pour répondre bien avant le timeout tvOS !
        async let frMovies = fetchCatalog(
            urlStr: "https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D/catalog/movie/tmdb.trending.json",
            type: "movie"
        )
        async let frSeries = fetchCatalog(
            urlStr: "https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D/catalog/series/tmdb.trending.json",
            type: "series"
        )
        async let cineMovies = fetchCatalog(
            urlStr: "https://v3-cinemeta.strem.io/catalog/movie/top.json",
            type: "movie"
        )
        async let cineSeries = fetchCatalog(
            urlStr: "https://v3-cinemeta.strem.io/catalog/series/top.json",
            type: "series"
        )
        let (tm, ts, cm, cs) = await (frMovies, frSeries, cineMovies, cineSeries)
        let m = tm.isEmpty ? cm : tm
        let s = ts.isEmpty ? cs : ts

        var merged: [TopShelfEntry] = []
        for i in 0..<6 {
            if i < m.count { merged.append(m[i]) }
            if i < s.count { merged.append(s[i]) }
        }
        return merged
    }

    private func fetchCatalog(urlStr: String, type: String) async -> [TopShelfEntry] {
        guard let url = URL(string: urlStr) else { return [] }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 2.4
        cfg.timeoutIntervalForResource = 2.8
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }

        var req = URLRequest(url: url)
        req.timeoutInterval = 2.4
        req.setValue("Mozilla/5.0 (AppleTV; CPU tvOS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: req),
              let resp = try? JSONDecoder().decode(FallbackCatalogResponse.self, from: data),
              let metas = resp.metas else {
            return []
        }
        let badge = type == "series" ? "À ne pas manquer • Série" : "À ne pas manquer • Film"
        return metas.prefix(6).compactMap { m in
            guard let img = m.background ?? m.poster, img.hasPrefix("http") else { return nil }
            return TopShelfEntry(
                id: m.id,
                type: m.type ?? type,
                name: m.name,
                episodeId: nil,
                episodeTitle: nil,
                contextBadge: badge,
                summary: m.description,
                backdropURL: img,
                posterURL: m.poster,
                localImageName: nil,
                genre: m.genres?.prefix(2).joined(separator: " • "),
                year: m.releaseInfo,
                progressPercent: nil
            )
        }
    }

    /// Filet intégré 100 % instantané si le réseau ou l'App Group échoue : l'écran d'accueil Apple TV n'affiche JAMAIS « indisponible ».
    private static let curatedInstantFallbackEntries: [TopShelfEntry] = [
        TopShelfEntry(id: "tt15239678", type: "movie", name: "Dune : Deuxième Partie", episodeId: nil, episodeTitle: nil, contextBadge: "À ne pas manquer • Film", summary: "Paul Atréides s'unit à Chani et aux Fremen sur Arrakis.", backdropURL: "https://images.metahub.space/background/medium/tt15239678/img", posterURL: "https://images.metahub.space/poster/medium/tt15239678/img", localImageName: nil, genre: "Science-Fiction • Aventure", year: "2024", progressPercent: nil),
        TopShelfEntry(id: "tt0452573", type: "series", name: "Kaamelott", episodeId: nil, episodeTitle: nil, contextBadge: "À ne pas manquer • Série", summary: "Le roi Arthur et les chevaliers de la Table Ronde en quête du Graal.", backdropURL: "https://images.metahub.space/background/medium/tt0452573/img", posterURL: "https://images.metahub.space/poster/medium/tt0452573/img", localImageName: nil, genre: "Comédie • Fantastique", year: "2005", progressPercent: nil),
        TopShelfEntry(id: "tt0816692", type: "movie", name: "Interstellar", episodeId: nil, episodeTitle: nil, contextBadge: "À ne pas manquer • Film", summary: "Un équipage voyage à travers un trou de ver pour sauver l'humanité.", backdropURL: "https://images.metahub.space/background/medium/tt0816692/img", posterURL: "https://images.metahub.space/poster/medium/tt0816692/img", localImageName: nil, genre: "Science-Fiction • Drame", year: "2014", progressPercent: nil),
        TopShelfEntry(id: "tt0903747", type: "series", name: "Breaking Bad", episodeId: nil, episodeTitle: nil, contextBadge: "À ne pas manquer • Série", summary: "Un professeur de chimie bascule dans le trafic pour protéger sa famille.", backdropURL: "https://images.metahub.space/background/medium/tt0903747/img", posterURL: "https://images.metahub.space/poster/medium/tt0903747/img", localImageName: nil, genre: "Drame • Policier", year: "2008", progressPercent: nil),
        TopShelfEntry(id: "tt0468569", type: "movie", name: "The Dark Knight", episodeId: nil, episodeTitle: nil, contextBadge: "À ne pas manquer • Film", summary: "Batman affronte le Joker dans les rues de Gotham City.", backdropURL: "https://images.metahub.space/background/medium/tt0468569/img", posterURL: "https://images.metahub.space/poster/medium/tt0468569/img", localImageName: nil, genre: "Action • Thriller", year: "2008", progressPercent: nil),
        TopShelfEntry(id: "tt11126994", type: "series", name: "Arcane", episodeId: nil, episodeTitle: nil, contextBadge: "À ne pas manquer • Série", summary: "Entre Piltover et Zaun, deux sœurs s'affrontent au cœur de la guerre.", backdropURL: "https://images.metahub.space/background/medium/tt11126994/img", posterURL: "https://images.metahub.space/poster/medium/tt11126994/img", localImageName: nil, genre: "Animation • Action", year: "2021", progressPercent: nil)
    ]
}
