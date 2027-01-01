import Foundation

struct ResolvedTrailerTrack: Sendable {
    let videoId: String
    let langTag: String // "VF" or "VO"
    let title: String
    let hlsUrl: String
    let durationSec: Int
    let captions: [StremioSubtitle]
}

struct TrailerBundle: Sendable {
    let vf: ResolvedTrailerTrack?
    let vo: ResolvedTrailerTrack?
    var hasAny: Bool { vf != nil || vo != nil }
}

/// Résolveur natif 100 % autonome des bandes-annonces officielles (VF en priorité -> VO en secours) :
/// - Découverte VF via TMDB API (fr-FR) + TMDB Public FR (tmdb.elfhosted.com)
/// - Découverte VO via TMDB API (en-US) + Cinemeta (v3-cinemeta.strem.io)
/// - Résolution directe du flux HLS (.m3u8) + sous-titres WebVTT via YouTube Innertube IOS
///   pour lecture native dans notre propre lecteur avec VF/VO, ST, Voix ST HD et AD !
actor TrailerResolver {
    static let shared = TrailerResolver()

    private var bundleCache: [String: (Date, TrailerBundle)] = [:]
    private var videoCache: [String: (Date, ResolvedTrailerTrack?)] = [:]
    private let iosUA = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; fr_FR)"

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        return URLSession(configuration: cfg)
    }()

    private func fetchJSON(_ urlStr: String) async -> [String: Any]? {
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return obj
    }

    private nonisolated func cleanVideoId(_ raw: String?) -> String {
        let s = (raw ?? "").replacingOccurrences(of: #"[^A-Za-z0-9_-]"#, with: "", options: .regularExpression)
        return String(s.prefix(16))
    }

    private nonisolated func extractTmdbCandidates(_ obj: [String: Any]?) -> [String] {
        guard let results = obj?["results"] as? [[String: Any]] else { return [] }
        var scored: [(Int, String)] = []
        for v in results {
            guard ((v["site"] as? String) ?? "").lowercased() == "youtube" else { continue }
            let key = cleanVideoId(v["key"] as? String)
            guard key.count >= 6 else { continue }
            let type = ((v["type"] as? String) ?? "").lowercased()
            let name = ((v["name"] as? String) ?? "").lowercased()
            var sc = 0
            if type == "trailer" { sc += 40 } else if type == "teaser" { sc += 15 }
            if (v["official"] as? Bool) == true { sc += 20 }
            if name.contains("vf") || name.contains("français") || name.contains("francais") || name.contains("bande-annonce") || name.contains("bande annonce") { sc += 15 }
            if name.contains("vost") { sc -= 10 }
            scored.append((-sc, key))
        }
        scored.sort { $0.0 < $1.0 }
        var seen = Set<String>()
        var out: [String] = []
        for (_, k) in scored where seen.insert(k).inserted {
            out.append(k)
        }
        return out
    }

    private nonisolated func extractStremioTrailers(_ obj: [String: Any]?) -> [String] {
        guard let meta = obj?["meta"] as? [String: Any],
              let trailers = meta["trailers"] as? [[String: Any]] else { return [] }
        var out: [String] = []
        for t in trailers {
            let k = cleanVideoId(t["source"] as? String)
            if k.count >= 6 && !out.contains(k) { out.append(k) }
        }
        return out
    }

    private func resolveVideoIos(_ videoId: String, langTag: String) async -> ResolvedTrailerTrack? {
        let vid = cleanVideoId(videoId)
        guard vid.count >= 6 else { return nil }
        let key = "\(vid):\(langTag)"
        if let cached = videoCache[key], Date().timeIntervalSince(cached.0) < 1200 {
            return cached.1
        }
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else { return nil }
        let bodyObj: [String: Any] = [
            "videoId": vid,
            "context": [
                "client": [
                    "clientName": "IOS",
                    "clientVersion": "20.10.4",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "hl": "fr",
                    "gl": "FR"
                ]
            ]
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyObj) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(iosUA, forHTTPHeaderField: "User-Agent")

        var resolved: ResolvedTrailerTrack? = nil
        if let (data, resp) = try? await session.data(for: req),
           let http = resp as? HTTPURLResponse,
           (200...299).contains(http.statusCode),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let status = ((json["playabilityStatus"] as? [String: Any])?["status"] as? String) ?? ""
            let sd = json["streamingData"] as? [String: Any]
            let hlsUrl = (sd?["hlsManifestUrl"] as? String) ?? ""
            if status == "OK" && !hlsUrl.isEmpty {
                let vd = json["videoDetails"] as? [String: Any]
                let title = (vd?["title"] as? String) ?? ""
                let dur = Int((vd?["lengthSeconds"] as? String) ?? "0") ?? 0
                let capsRaw = (((json["captions"] as? [String: Any])?["playerCaptionsTracklistRenderer"] as? [String: Any])?["captionTracks"] as? [[String: Any]]) ?? []
                var subs: [StremioSubtitle] = []
                var enBaseUrl = ""
                var firstBaseUrl = ""
                for (i, c) in capsRaw.enumerated() {
                    guard let baseU = (c["baseUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !baseU.isEmpty else { continue }
                    let lc = ((c["languageCode"] as? String) ?? "").lowercased()
                    if firstBaseUrl.isEmpty { firstBaseUrl = baseU }
                    if enBaseUrl.isEmpty && lc.hasPrefix("en") { enBaseUrl = baseU }
                    let vttUrl = baseU.contains("fmt=") ? baseU : "\(baseU)\(baseU.contains("?") ? "&" : "?")fmt=vtt"
                    subs.append(StremioSubtitle(id: "yt_cap_\(vid)_\(i)", url: vttUrl, lang: lc.hasPrefix("fr") ? "fra" : (lc.isEmpty ? "und" : lc)))
                }
                // Si aucune piste FR native, ajouter la traduction FR officielle YouTube (&tlang=fr&fmt=vtt) pour VOSTFR + VoiceOver !
                if !subs.contains(where: \.isFrench) {
                    let srcBase = enBaseUrl.isEmpty ? firstBaseUrl : enBaseUrl
                    if !srcBase.isEmpty {
                        let sep = srcBase.contains("?") ? "&" : "?"
                        subs.insert(StremioSubtitle(id: "yt_cap_\(vid)_fr_tr", url: "\(srcBase)\(sep)tlang=fr&fmt=vtt", lang: "fra"), at: 0)
                    }
                }
                subs.sort { ($0.isFrench ? 0 : 1) < ($1.isFrench ? 0 : 1) }
                resolved = ResolvedTrailerTrack(videoId: vid, langTag: langTag, title: title, hlsUrl: hlsUrl, durationSec: dur, captions: subs)
            }
        }
        videoCache[key] = (Date(), resolved)
        return resolved
    }

    func discover(itemId: String, itemType: String, tmdbKey: String? = nil) async -> TrailerBundle {
        let normType = (itemType == "movie") ? "movie" : "series"
        let cleanId = itemId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanId.isEmpty else { return TrailerBundle(vf: nil, vo: nil) }
        let key = (tmdbKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cacheKey = "\(normType):\(cleanId):\(!key.isEmpty)"
        if let cached = bundleCache[cacheKey], Date().timeIntervalSince(cached.0) < 1200 {
            return cached.1
        }

        let encId = cleanId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanId
        let tmdbEp = (normType == "movie") ? "movie" : "tv"

        async let tmdbTask: ([String], [String]) = {
            guard !key.isEmpty else { return ([], []) }
            let encKey = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
            var tid = ""
            if cleanId.hasPrefix("tmdb:") {
                tid = String(cleanId.dropFirst(5)).components(separatedBy: ":").first ?? ""
            } else if cleanId.hasPrefix("tt") {
                if let fd = await self.fetchJSON("https://api.themoviedb.org/3/find/\(encId)?api_key=\(encKey)&external_source=imdb_id") {
                    let arr = (fd[normType == "movie" ? "movie_results" : "tv_results"] as? [[String: Any]])
                        ?? (fd["movie_results"] as? [[String: Any]])
                        ?? (fd["tv_results"] as? [[String: Any]])
                    if let idNum = arr?.first?["id"] as? Int, idNum > 0 { tid = String(idNum) }
                }
            }
            guard !tid.isEmpty else { return ([], []) }
            async let frObj = self.fetchJSON("https://api.themoviedb.org/3/\(tmdbEp)/\(tid)/videos?api_key=\(encKey)&language=fr-FR")
            async let enObj = self.fetchJSON("https://api.themoviedb.org/3/\(tmdbEp)/\(tid)/videos?api_key=\(encKey)&language=en-US")
            return await (self.extractTmdbCandidates(frObj), self.extractTmdbCandidates(enObj))
        }()

        async let pubFrTask: [String] = {
            let d = await self.fetchJSON("https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D/meta/\(normType)/\(encId).json")
            return self.extractStremioTrailers(d)
        }()

        async let cmVoTask: [String] = {
            let d = await self.fetchJSON("https://v3-cinemeta.strem.io/meta/\(normType)/\(encId).json")
            return self.extractStremioTrailers(d)
        }()

        let ((apiVf, apiVo), pubFr, cmVo) = await (tmdbTask, pubFrTask, cmVoTask)
        var vfIds: [String] = []
        for k in (apiVf + pubFr) where !vfIds.contains(k) { vfIds.append(k) }
        var voIds: [String] = []
        for k in (apiVo + cmVo) where !voIds.contains(k) { voIds.append(k) }

        let vfDistinct = vfIds.filter { !voIds.contains($0) }.isEmpty ? vfIds : vfIds.filter { !voIds.contains($0) }
        let voDistinct = voIds.filter { !vfDistinct.contains($0) }.isEmpty ? voIds : voIds.filter { !vfDistinct.contains($0) }

        async let vfResolved: ResolvedTrailerTrack? = {
            for k in vfDistinct.prefix(3) {
                if let r = await self.resolveVideoIos(k, langTag: "VF") { return r }
            }
            return nil
        }()
        async let voResolved: ResolvedTrailerTrack? = {
            for k in voDistinct.prefix(3) {
                if let r = await self.resolveVideoIos(k, langTag: "VO") { return r }
            }
            return nil
        }()

        let (vfTrack, voTrack) = await (vfResolved, voResolved)
        let same = (vfTrack != nil && voTrack != nil && vfTrack?.videoId == voTrack?.videoId && !vfIds.contains(where: { !voIds.contains($0) }))
        let bundle = TrailerBundle(vf: same ? nil : vfTrack, vo: voTrack ?? vfTrack)
        if bundle.hasAny {
            bundleCache[cacheKey] = (Date(), bundle)
        }
        return bundle
    }
}
