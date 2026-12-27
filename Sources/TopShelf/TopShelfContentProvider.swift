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

        // Premier démarrage (avant ouverture de l'app) ou App Group non encore rempli :
        // charge rapidement (< 4s) les films & séries À l'affiche en français pour ne jamais montrer d'écran noir.
        Task {
            let liveEntries = await fetchLiveFallbackFeatured()
            let items = liveEntries.compactMap { makeCarouselItem(from: $0, cacheDir: dir) }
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
        async let frMovies = fetchCatalog(
            urlStr: "https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D/catalog/movie/tmdb.trending.json",
            type: "movie"
        )
        async let frSeries = fetchCatalog(
            urlStr: "https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D/catalog/series/tmdb.trending.json",
            type: "series"
        )
        let (tm, ts) = await (frMovies, frSeries)
        var m = tm
        var s = ts
        if m.isEmpty { m = await fetchCatalog(urlStr: "https://v3-cinemeta.strem.io/catalog/movie/top.json", type: "movie") }
        if s.isEmpty { s = await fetchCatalog(urlStr: "https://v3-cinemeta.strem.io/catalog/series/top.json", type: "series") }

        var merged: [TopShelfEntry] = []
        for i in 0..<5 {
            if i < m.count { merged.append(m[i]) }
            if i < s.count { merged.append(s[i]) }
        }
        return merged
    }

    private func fetchCatalog(urlStr: String, type: String) async -> [TopShelfEntry] {
        guard let url = URL(string: urlStr) else { return [] }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 3.5
        cfg.timeoutIntervalForResource = 4.0
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }

        var req = URLRequest(url: url)
        req.timeoutInterval = 3.5
        req.setValue("Mozilla/5.0 (AppleTV; CPU tvOS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: req),
              let resp = try? JSONDecoder().decode(FallbackCatalogResponse.self, from: data),
              let metas = resp.metas else {
            return []
        }
        let badge = type == "series" ? "À l'affiche • Série" : "À l'affiche • Film"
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
}
