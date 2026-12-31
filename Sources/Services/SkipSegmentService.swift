import Foundation

enum SkipSegmentKind: String, Codable, Equatable, Sendable {
    case recap = "recap"
    case intro = "intro"
    case outro = "outro"

    var buttonTitle: String {
        switch self {
        case .recap: return "Passer le récap"
        case .intro: return "Passer l'intro"
        case .outro: return "Passer l'outro"
        }
    }

    var systemImage: String {
        switch self {
        case .recap, .intro, .outro: return "forward.fill"
        }
    }
}

struct SkipSegment: Identifiable, Equatable, Sendable {
    var id: String { "\(kind.rawValue)_\(Int(startSeconds))_\(Int(endSeconds))" }
    let kind: SkipSegmentKind
    let startSeconds: Double
    let endSeconds: Double
    let source: String
}

/// Détection multi-sources des intros, récaps et outros (génériques) :
/// 1) IntroDB (séries live-action, animés & films via IMDb ID)
/// 2) ARM (IMDb/TMDB -> MAL) + AniSkip (horodatages précis OP / ED / Recap pour animés)
/// 3) Fusion avec les chapitres MKV natifs extraits par VLCKit
/// Toujours 100 % cliquable par l'utilisateur (JAMAIS de saut automatique).
final class SkipSegmentService {
    static let shared = SkipSegmentService()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        return URLSession(configuration: cfg)
    }()

    private init() {}

    func fetchSegments(
        contentId: String,
        contentType: String,
        episodeId: String?,
        durationSeconds: Double
    ) async -> [SkipSegment] {
        let parsed = parseSeasonEpisode(from: episodeId)
        let baseId = cleanBaseId(contentId)
        let imdbId: String? = baseId.hasPrefix("tt") ? baseId : await resolveImdbId(from: baseId, type: contentType)

        async let introDbSegs = fetchIntroDB(
            imdbId: imdbId,
            season: parsed?.season,
            episode: parsed?.episode,
            isMovie: contentType == "movie"
        )
        async let aniSkipSegs = fetchAniSkip(
            imdbId: imdbId,
            baseId: baseId,
            episode: parsed?.episode,
            durationSeconds: durationSeconds,
            isMovie: contentType == "movie"
        )

        let a = await introDbSegs
        let b = await aniSkipSegs
        return mergeSegments(primary: a, secondary: b)
    }

    func mergeSegments(primary: [SkipSegment], secondary: [SkipSegment]) -> [SkipSegment] {
        var result: [SkipSegment] = []
        var seenKinds = Set<SkipSegmentKind>()
        for seg in primary where seg.endSeconds > seg.startSeconds + 3 {
            result.append(seg)
            seenKinds.insert(seg.kind)
        }
        for seg in secondary where seg.endSeconds > seg.startSeconds + 3 {
            if !seenKinds.contains(seg.kind) {
                result.append(seg)
                seenKinds.insert(seg.kind)
            }
        }
        return result.sorted { $0.startSeconds < $1.startSeconds }
    }

    /// Classe un chapitre MKV VLCKit en `.intro`, `.recap`, `.outro` ou `nil`.
    static func classifyChapterName(_ rawName: String, startSeconds: Double, durationSeconds: Double) -> SkipSegmentKind? {
        let n = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !n.isEmpty else { return nil }
        if n == "op" || n.hasPrefix("op ") || n.contains("opening") || n.contains("intro")
            || n.contains("générique de début") || n.contains("generique de debut")
            || n.contains("title sequence") || n.contains("theme song") {
            return .intro
        }
        if n.contains("recap") || n.contains("récap") || n.contains("previously") || n.contains("précédemment") {
            return .recap
        }
        if n == "ed" || n.hasPrefix("ed ") || n.contains("ending") || n.contains("outro")
            || n.contains("credits") || n.contains("crédits") || n.contains("générique")
            || n.contains("generique") || n.contains("closing") {
            if durationSeconds <= 0 || startSeconds >= durationSeconds * 0.55 {
                return .outro
            }
        }
        return nil
    }

    // MARK: - IntroDB (https://api.introdb.app/segments)

    private func fetchIntroDB(
        imdbId: String?,
        season: Int?,
        episode: Int?,
        isMovie: Bool
    ) async -> [SkipSegment] {
        guard let imdbId, imdbId.hasPrefix("tt") else { return [] }
        var comps = URLComponents(string: "https://api.introdb.app/segments")
        var q = [URLQueryItem(name: "imdb_id", value: imdbId)]
        if !isMovie, let s = season, let e = episode {
            q.append(URLQueryItem(name: "season", value: String(s)))
            q.append(URLQueryItem(name: "episode", value: String(e)))
        }
        comps?.queryItems = q
        guard let url = comps?.url else { return [] }

        var req = URLRequest(url: url)
        req.setValue("PirateFlix/6.10.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return []
        }

        var out: [SkipSegment] = []
        let mapping: [(String, SkipSegmentKind)] = [
            ("recap", .recap),
            ("intro", .intro),
            ("outro", .outro)
        ]
        for (key, kind) in mapping {
            if let obj = json[key] as? [String: Any] {
                let start = (obj["start_sec"] as? Double)
                    ?? Double(obj["start_sec"] as? Int ?? -1)
                    ?? (((obj["start_ms"] as? Double) ?? -1000) / 1000.0)
                let end = (obj["end_sec"] as? Double)
                    ?? Double(obj["end_sec"] as? Int ?? -1)
                    ?? (((obj["end_ms"] as? Double) ?? -1000) / 1000.0)
                if start >= 0 && end > start + 3 {
                    out.append(SkipSegment(kind: kind, startSeconds: start, endSeconds: end, source: "introdb"))
                }
            }
        }
        return out
    }

    // MARK: - ARM + AniSkip (Animés : OP / ED / Recap)

    private func fetchAniSkip(
        imdbId: String?,
        baseId: String,
        episode: Int?,
        durationSeconds: Double,
        isMovie: Bool
    ) async -> [SkipSegment] {
        guard !isMovie, let ep = episode, ep > 0 else { return [] }
        let malId: Int?
        if baseId.lowercased().hasPrefix("mal:"), let direct = Int(baseId.dropFirst(4)) {
            malId = direct
        } else {
            malId = await resolveMalIdViaARM(imdbId: imdbId, baseId: baseId)
        }
        guard let malId, malId > 0 else { return [] }

        let epLen = durationSeconds > 60 ? Int(durationSeconds.rounded()) : 0
        let urlStr = "https://api.aniskip.com/v2/skip-times/\(malId)/\(ep)?types=op&types=ed&types=recap&episodeLength=\(epLen)"
        guard let url = URL(string: urlStr) else { return [] }
        var req = URLRequest(url: url)
        req.setValue("PirateFlix/6.10.0", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (json["found"] as? Bool) == true,
              let results = json["results"] as? [[String: Any]] else {
            return []
        }

        var out: [SkipSegment] = []
        for row in results {
            guard let interval = row["interval"] as? [String: Any],
                  let start = (interval["startTime"] as? Double) ?? (interval["startTime"] as? Int).map(Double.init),
                  let end = (interval["endTime"] as? Double) ?? (interval["endTime"] as? Int).map(Double.init),
                  end > start + 3 else { continue }
            let t = (row["skipType"] as? String ?? "").lowercased()
            let kind: SkipSegmentKind?
            switch t {
            case "op", "mixed-op": kind = .intro
            case "ed", "mixed-ed": kind = .outro
            case "recap": kind = .recap
            default: kind = nil
            }
            if let kind {
                out.append(SkipSegment(kind: kind, startSeconds: start, endSeconds: end, source: "aniskip"))
            }
        }
        return out
    }

    private func resolveMalIdViaARM(imdbId: String?, baseId: String) async -> Int? {
        var candidates: [String] = []
        if let imdbId, imdbId.hasPrefix("tt") {
            candidates.append("https://arm.haglund.dev/api/v2/imdb?id=\(imdbId)")
        }
        if baseId.lowercased().hasPrefix("tmdb:") {
            let tid = String(baseId.dropFirst(5))
            candidates.append("https://arm.haglund.dev/api/v2/themoviedb?id=\(tid)")
        }
        if baseId.lowercased().hasPrefix("kitsu:") {
            let kid = String(baseId.dropFirst(6))
            candidates.append("https://arm.haglund.dev/api/v2/kitsu?id=\(kid)")
        }

        for urlStr in candidates {
            guard let url = URL(string: urlStr) else { continue }
            guard let (data, resp) = try? await session.data(from: url),
                  let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status) else {
                continue
            }
            if let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]],
               let first = arr.first,
               let mal = first["myanimelist"] as? Int, mal > 0 {
                return mal
            }
            if let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let mal = dict["myanimelist"] as? Int, mal > 0 {
                return mal
            }
        }
        return nil
    }

    private func resolveImdbId(from baseId: String, type: String) async -> String? {
        guard baseId.lowercased().hasPrefix("tmdb:") else { return nil }
        let tid = String(baseId.dropFirst(5))
        guard let url = URL(string: "https://arm.haglund.dev/api/v2/themoviedb?id=\(tid)") else { return nil }
        guard let (data, resp) = try? await session.data(from: url),
              let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status) else {
            return nil
        }
        if let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]],
           let imdb = arr.first?["imdb"] as? String, imdb.hasPrefix("tt") {
            return imdb
        }
        if let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let imdb = dict["imdb"] as? String, imdb.hasPrefix("tt") {
            return imdb
        }
        return nil
    }

    private func cleanBaseId(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("tt") {
            return trimmed.split(separator: ":").first.map(String.init) ?? trimmed
        }
        let parts = trimmed.split(separator: ":")
        if parts.count >= 2 {
            return "\(parts[0]):\(parts[1])"
        }
        return trimmed
    }

    private func parseSeasonEpisode(from episodeId: String?) -> (season: Int, episode: Int)? {
        guard let episodeId else { return nil }
        let parts = episodeId.split(separator: ":")
        guard parts.count >= 3,
              let s = Int(parts[parts.count - 2]),
              let e = Int(parts[parts.count - 1]) else { return nil }
        return (s, e)
    }
}
