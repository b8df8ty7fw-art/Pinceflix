import SwiftUI

struct CalendarEntry: Identifiable, Hashable {
    let id: String
    let kind: String // "episode" | "movie"
    let dateIso: String // YYYY-MM-DD
    let airTime: String? // "HH:mm" heure locale France (séries uniquement, nil pour cinéma)
    let title: String
    let subtitle: String?
    let episodeCode: String?
    let overview: String?
    let poster: String?
    let isFollowed: Bool
    let isRecommended: Bool
    let preview: MetaPreview
}

enum CalendarService {
    private static let publicTmdbFr = "https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D"
    private static let parisTimeZone = TimeZone(identifier: "Europe/Paris") ?? .current

    private static var parisCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = parisTimeZone
        return cal
    }

    static func parseIsoDate(_ iso: String?) -> Date? {
        guard let raw = iso?.trimmingCharacters(in: .whitespacesAndNewlines), raw.count >= 10 else { return nil }
        let prefix = String(raw.prefix(10))
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = parisTimeZone
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: prefix)
    }

    static func todayStart() -> Date {
        parisCalendar.startOfDay(for: Date())
    }

    static func formatFrenchDateHeader(_ iso: String) -> String {
        guard let date = parseIsoDate(iso) else { return iso }
        let diff = parisCalendar.dateComponents([.day], from: todayStart(), to: parisCalendar.startOfDay(for: date)).day ?? 0
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.timeZone = parisTimeZone
        f.dateFormat = "EEEE d MMMM yyyy"
        let raw = f.string(from: date)
        let full = raw.prefix(1).uppercased() + raw.dropFirst()
        switch diff {
        case 0: return "Aujourd'hui • \(full)"
        case 1: return "Demain • \(full)"
        case -1: return "Hier • \(full)"
        default: return full
        }
    }

    static func countdownLabel(_ iso: String) -> String {
        guard let date = parseIsoDate(iso) else { return "" }
        let diff = parisCalendar.dateComponents([.day], from: todayStart(), to: parisCalendar.startOfDay(for: date)).day ?? 0
        switch diff {
        case 0: return "Aujourd'hui"
        case 1: return "Demain"
        case 2...13: return "Dans \(diff) jours"
        case 14...55: return "Dans \(diff / 7) semaines"
        case let d where d > 55: return "Dans \(max(2, d / 30)) mois"
        case -1: return "Hier"
        default: return "Il y a \(-diff) j"
        }
    }

    private static func todayIsoString() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = parisTimeZone
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    static func formatShortFrenchDate(_ iso: String) -> String {
        guard let date = parseIsoDate(iso) else { return iso }
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.timeZone = parisTimeZone
        f.dateFormat = "d MMM"
        return f.string(from: date)
    }

    /// Convertit un timestamp ISO-8601 (ex. TVMaze `2026-12-28T01:00:00+00:00`) en (dateIso, heure) STRICTEMENT en heure de Paris (Europe/Paris, été/hiver auto).
    static func parisDateTimeFromIso(_ raw: String?) -> (String, String)? {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), s.contains("T"), s.count >= 16 else { return nil }
        let lower = s.lowercased()
        // Ignore uniquement les placeholders date-seule minuit UTC (TMDB/Cinemeta)
        if lower.hasSuffix("t00:00:00z") || lower.hasSuffix("t00:00:00.000z") { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var parsed = iso.date(from: s)
        if parsed == nil {
            iso.formatOptions = [.withInternetDateTime]
            parsed = iso.date(from: s)
        }
        guard let date = parsed else { return nil }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = parisTimeZone
        df.dateFormat = "yyyy-MM-dd"
        let tf = DateFormatter()
        tf.locale = Locale(identifier: "fr_FR")
        tf.timeZone = parisTimeZone
        tf.dateFormat = "HH'h'mm"
        return (df.string(from: date), tf.string(from: date))
    }

    /// Convertit une date + heure locale d'origine (ex. 2026-12-27 20:00 America/New_York) en (dateIso, heure) exacte en France (ex. 2026-12-28, 02h00).
    static func convertOriginToParis(airDateIso: String, originTimeHm: String, originTzId: String) -> (String, String) {
        let cleanDate = String(airDateIso.trimmingCharacters(in: .whitespacesAndNewlines).prefix(10))
        let cleanTime = String(originTimeHm.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "h", with: ":").prefix(5))
        guard cleanDate.count == 10, cleanTime.count == 5 else {
            return (cleanDate, cleanTime.replacingOccurrences(of: ":", with: "h"))
        }
        let tz = TimeZone(identifier: originTzId.isEmpty ? "America/New_York" : originTzId) ?? TimeZone(identifier: "America/New_York") ?? parisTimeZone
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = tz
        parser.dateFormat = "yyyy-MM-dd HH:mm"
        guard let d = parser.date(from: "\(cleanDate) \(cleanTime)") else {
            return (cleanDate, cleanTime.replacingOccurrences(of: ":", with: "h"))
        }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = parisTimeZone
        df.dateFormat = "yyyy-MM-dd"
        let tf = DateFormatter()
        tf.locale = Locale(identifier: "fr_FR")
        tf.timeZone = parisTimeZone
        tf.dateFormat = "HH'h'mm"
        return (df.string(from: d), tf.string(from: d))
    }

    static func inferOriginSchedule(networkNames: [String] = [], originCountries: [String] = [], originalLanguage: String? = nil) -> (String, String) {
        let joined = networkNames.joined(separator: " ").lowercased()
        let countries = Set(originCountries.map { $0.uppercased() })
        let lang = (originalLanguage ?? "").lowercased()
        if joined.contains("netflix") || joined.contains("disney") || joined.contains("apple") || joined.contains("paramount") || joined.contains("hulu") || joined.contains("peacock") {
            return ("00:00", "America/Los_Angeles")
        }
        if joined.contains("prime") || joined.contains("amazon") {
            return ("00:00", "UTC")
        }
        if joined.contains("fox") || joined.contains("abc") || joined.contains("cbs") || joined.contains("nbc") || joined.contains("cw") || joined.contains("comedy central") {
            return ("20:00", "America/New_York")
        }
        if joined.contains("hbo") || joined.contains("max") || joined.contains("showtime") || joined.contains("starz") || joined.contains("amc") || joined.contains("fx") || joined.contains("syfy") {
            return ("21:00", "America/New_York")
        }
        if joined.contains("tf1") || joined.contains("france ") || joined.contains("m6") || joined.contains("arte") || joined.contains("canal") || joined.contains("ocs") || countries.contains("FR") || lang == "fr" {
            return ("21:10", "Europe/Paris")
        }
        if joined.contains("bbc") || joined.contains("itv") || joined.contains("channel 4") || joined.contains("sky") || countries.contains("GB") {
            return ("21:00", "Europe/London")
        }
        if joined.contains("crunchyroll") || joined.contains("tokyo") || joined.contains("mbs") || joined.contains("fuji") || joined.contains("nhk") || countries.contains("JP") || lang == "ja" {
            return ("23:30", "Asia/Tokyo")
        }
        if countries.contains("KR") || lang == "ko" {
            return ("22:00", "Asia/Seoul")
        }
        if countries.contains("US") {
            return ("20:00", "America/New_York")
        }
        return ("00:00", "America/Los_Angeles")
    }

    private struct TvMazeEpInfo {
        let season: Int
        let episode: Int
        let code: String
        let name: String
        let parisDateIso: String
        let parisTime: String
        let summary: String?
    }

    private struct TvMazeShowSchedule {
        let showName: String
        let scheduleTime: String?
        let originTimezone: String?
        let networkNames: [String]
        let episodesByCode: [String: TvMazeEpInfo]
        let allFutureEpisodes: [TvMazeEpInfo]
    }

    private static func stripHtml(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let cleaned = raw.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func fetchTvMazeSchedule(imdbId: String?, showName: String, recentCutoff: Date) async -> TvMazeShowSchedule? {
        var showObj: [String: Any]? = nil
        if let imdbId, imdbId.hasPrefix("tt"),
           let txt = await StremioClient.shared.fetchRawString("https://api.tvmaze.com/lookup/shows?imdb=\(imdbId)"),
           let d = txt.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            showObj = obj
        }
        if showObj == nil && !showName.isEmpty,
           let q = showName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let txt = await StremioClient.shared.fetchRawString("https://api.tvmaze.com/singlesearch/shows?q=\(q)"),
           let d = txt.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            showObj = obj
        }
        guard let show = showObj, let tvmId = show["id"] as? Int, tvmId > 0 else { return nil }
        let netObj = show["network"] as? [String: Any]
        let webObj = show["webChannel"] as? [String: Any]
        let netNames = [netObj?["name"] as? String, webObj?["name"] as? String].compactMap { $0?.nilIfEmpty }
        let tzId = ((netObj?["country"] as? [String: Any])?["timezone"] as? String)?.nilIfEmpty
            ?? ((webObj?["country"] as? [String: Any])?["timezone"] as? String)?.nilIfEmpty
        let schedTimeRaw = ((show["schedule"] as? [String: Any])?["time"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let schedTime = (schedTimeRaw?.count == 5 && schedTimeRaw?.contains(":") == true) ? schedTimeRaw : nil

        guard let epsTxt = await StremioClient.shared.fetchRawString("https://api.tvmaze.com/shows/\(tvmId)/episodes"),
              let ed = epsTxt.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: ed) as? [[String: Any]] else { return nil }

        var byCode: [String: TvMazeEpInfo] = [:]
        var future: [TvMazeEpInfo] = []
        let (defTime, defTz) = inferOriginSchedule(networkNames: netNames)

        for ep in arr {
            let sNum = ep["season"] as? Int ?? 0
            let eNum = ep["number"] as? Int ?? 0
            guard sNum > 0, eNum > 0 else { continue }
            let airstamp = ep["airstamp"] as? String
            let airdate = (ep["airdate"] as? String).map { String($0.prefix(10)) } ?? ""
            let airtimeRaw = (ep["airtime"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let parisPair: (String, String)? = parisDateTimeFromIso(airstamp) ?? {
                guard airdate.count == 10 else { return nil }
                let useTime = (airtimeRaw.count == 5 && airtimeRaw.contains(":")) ? airtimeRaw : (schedTime ?? defTime)
                let useTz = tzId ?? defTz
                return convertOriginToParis(airDateIso: airdate, originTimeHm: useTime, originTzId: useTz)
            }()
            guard let (pDate, pTime) = parisPair, let parsedDate = parseIsoDate(pDate), parsedDate >= recentCutoff else { continue }
            let code = String(format: "S%02dE%02d", sNum, eNum)
            let info = TvMazeEpInfo(
                season: sNum,
                episode: eNum,
                code: code,
                name: (ep["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                parisDateIso: pDate,
                parisTime: pTime,
                summary: stripHtml(ep["summary"] as? String)
            )
            byCode[code] = info
            future.append(info)
        }
        return TvMazeShowSchedule(
            showName: (show["name"] as? String)?.nilIfEmpty ?? showName,
            scheduleTime: schedTime,
            originTimezone: tzId,
            networkNames: netNames,
            episodesByCode: byCode,
            allFutureEpisodes: future
        )
    }

    private static func matchesUserTaste(genres: [String]?, genreWeights: [String: Double]) -> Bool {
        guard !genreWeights.isEmpty else { return false }
        let translated = StremioClient.translateGenres(genres) ?? genres ?? []
        var score: Double = 0
        for g in translated {
            score += genreWeights[g.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] ?? 0
        }
        return score >= 1.0
    }

    static func loadCalendar(
        followedSeries: [MetaPreview],
        followedMovies: [MetaPreview],
        tmdbApiKey: String?,
        genreWeights: [String: Double] = [:],
        kidsMode: Bool = false
    ) async -> [CalendarEntry] {
        let today = todayStart()
        let recentCutoff = parisCalendar.date(byAdding: .day, value: -7, to: today) ?? today
        let maxFuture = parisCalendar.date(byAdding: .day, value: 730, to: today) ?? today
        let followedIds = Set((followedSeries + followedMovies).map { ($0.id.components(separatedBy: ":").first ?? $0.id).lowercased() })
        let followedNames = Set((followedSeries + followedMovies).map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        let key = tmdbApiKey?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty

        actor Collector {
            var list: [CalendarEntry] = []
            var seen = Set<String>()
            func add(_ e: CalendarEntry, cutoff: Date, maxF: Date, kidsOnly: Bool) {
                guard let d = CalendarService.parseIsoDate(e.dateIso), d >= cutoff, d <= maxF else { return }
                if kidsOnly && !StremioClient.isAllowedInKidsMode(e.preview) { return }
                let normTitle = e.title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                let k = (e.kind == "episode" && !(e.episodeCode ?? "").isEmpty)
                    ? "episode:\(normTitle):\(e.episodeCode!)"
                    : "\(e.kind):\(normTitle):\(e.dateIso)"
                if seen.insert(k).inserted { list.append(e) }
            }
            func movieCount() -> Int { list.filter { $0.kind == "movie" }.count }
            func all() -> [CalendarEntry] { list }
        }
        let collector = Collector()

        // Dédupliquer les séries suivies (jusqu'à 24 séries suivies)
        var uniqSeries: [MetaPreview] = []
        var seenSer = Set<String>()
        for s in followedSeries {
            let b = s.id.components(separatedBy: ":").first ?? s.id
            if seenSer.insert(b).inserted { uniqSeries.append(s) }
            if uniqSeries.count >= 24 { break }
        }

        await withTaskGroup(of: Void.self) { group in
            // 1) TOUS les épisodes planifiés jusqu'à la fin de saison & saisons suivantes (fuseau exact Europe/Paris !)
            for ser in uniqSeries {
                group.addTask {
                    let baseId = ser.id.components(separatedBy: ":").first ?? ser.id
                    async let tvmTask = fetchTvMazeSchedule(imdbId: baseId.hasPrefix("tt") ? baseId : nil, showName: ser.name, recentCutoff: recentCutoff)
                    var displayTitle = ser.name
                    var displayPoster = ser.poster
                    var showPreview = ser
                    var addedFromTmdbOrMeta = 0
                    let tvm = await tvmTask

                    if let key {
                        if let tid = await resolveTmdbTvId(baseId: baseId, apiKey: key),
                           let txt = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/tv/\(tid)?api_key=\(key)&language=fr-FR"),
                           let d = txt.data(using: .utf8),
                           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                            displayTitle = (obj["name"] as? String)?.nilIfEmpty ?? ser.name
                            displayPoster = (obj["poster_path"] as? String)?.nilIfEmpty.map { "https://image.tmdb.org/t/p/w500\($0)" } ?? ser.poster
                            let showOv = (obj["overview"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            let netNames = ((obj["networks"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }
                            let originC = (obj["origin_country"] as? [String]) ?? []
                            let origLang = obj["original_language"] as? String
                            let (defTime, defTz) = inferOriginSchedule(networkNames: netNames + (tvm?.networkNames ?? []), originCountries: originC, originalLanguage: origLang)
                            let useTime = tvm?.scheduleTime ?? defTime
                            let useTz = tvm?.originTimezone ?? defTz
                            let tmdbGenres = ((obj["genres"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }
                            showPreview = MetaPreview(id: ser.id, type: ser.type, name: displayTitle, poster: displayPoster, background: ser.background, description: showOv.nilIfEmpty ?? ser.description, releaseInfo: ser.releaseInfo, imdbRating: ser.imdbRating, genres: tmdbGenres.isEmpty ? ser.genres : tmdbGenres)

                            var seasonSet = Set<Int>()
                            let nxtS = (obj["next_episode_to_air"] as? [String: Any])?["season_number"] as? Int ?? 0
                            let lastS = (obj["last_episode_to_air"] as? [String: Any])?["season_number"] as? Int ?? 0
                            let maxS = obj["number_of_seasons"] as? Int ?? 0
                            if nxtS > 0 { seasonSet.insert(nxtS) }
                            if lastS > 0 { seasonSet.insert(lastS) }
                            if maxS > 0 { seasonSet.insert(maxS) }
                            if let seasons = obj["seasons"] as? [[String: Any]] {
                                for so in seasons {
                                    let sn = so["season_number"] as? Int ?? 0
                                    let sAir = (so["air_date"] as? String).map { String($0.prefix(10)) }
                                    if sn > 0 && (sn >= max(nxtS, max(lastS, 1)) || (parseIsoDate(sAir).map { $0 >= recentCutoff } ?? false)) {
                                        seasonSet.insert(sn)
                                    }
                                }
                            }

                            for sTarget in seasonSet.sorted().suffix(3) {
                                guard let sTxt = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/tv/\(tid)/season/\(sTarget)?api_key=\(key)&language=fr-FR"),
                                      let sd = sTxt.data(using: .utf8),
                                      let sObj = try? JSONSerialization.jsonObject(with: sd) as? [String: Any],
                                      let eps = sObj["episodes"] as? [[String: Any]] else { continue }
                                for (ei, ep) in eps.enumerated() {
                                    guard let airRaw = ep["air_date"] as? String, airRaw.count >= 10 else { continue }
                                    let air = String(airRaw.prefix(10))
                                    let sNum = ep["season_number"] as? Int ?? sTarget
                                    let eNum = ep["episode_number"] as? Int ?? (ei + 1)
                                    guard sNum > 0, eNum > 0 else { continue }
                                    let code = String(format: "S%02dE%02d", sNum, eNum)
                                    let tvmEp = tvm?.episodesByCode[code]
                                    let (pDate, pTime) = tvmEp.map { ($0.parisDateIso, $0.parisTime) }
                                        ?? convertOriginToParis(airDateIso: air, originTimeHm: useTime, originTzId: useTz)
                                    guard let ad = parseIsoDate(pDate), ad >= recentCutoff else { continue }
                                    let rawT = ((ep["name"] as? String)?.nilIfEmpty ?? tvmEp?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                    let epT = (!rawT.isEmpty && StremioClient.needsFrenchTranslation(rawT)) ? await StremioClient.shared.translateToFrench(rawT) : rawT
                                    let rawOv = ((ep["overview"] as? String)?.nilIfEmpty ?? tvmEp?.summary ?? showOv).trimmingCharacters(in: .whitespacesAndNewlines)
                                    let ov = (!rawOv.isEmpty && StremioClient.needsFrenchTranslation(rawOv)) ? await StremioClient.shared.translateToFrench(rawOv) : rawOv
                                    await collector.add(
                                        CalendarEntry(id: "fep_\(baseId)_\(code)", kind: "episode", dateIso: pDate, airTime: pTime, title: displayTitle, subtitle: epT.isEmpty ? code : "\(code) • \(epT)", episodeCode: code, overview: ov.nilIfEmpty, poster: displayPoster, isFollowed: true, isRecommended: true, preview: showPreview),
                                        cutoff: recentCutoff, maxF: maxFuture, kidsOnly: kidsMode
                                    )
                                    addedFromTmdbOrMeta += 1
                                }
                            }
                        }
                    }

                    if addedFromTmdbOrMeta == 0 && (baseId.hasPrefix("tt") || baseId.hasPrefix("tmdb:")) {
                        let enc = baseId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? baseId
                        if let txt = await StremioClient.shared.fetchRawString("\(publicTmdbFr)/meta/series/\(enc).json"),
                           let d = txt.data(using: .utf8),
                           let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                           let meta = root["meta"] as? [String: Any],
                           let videos = meta["videos"] as? [[String: Any]] {
                            displayTitle = (meta["name"] as? String)?.nilIfEmpty ?? ser.name
                            displayPoster = (meta["poster"] as? String)?.hasPrefix("http") == true ? (meta["poster"] as? String) : ser.poster
                            let metaGenres = (meta["genres"] as? [String]) ?? ser.genres
                            showPreview = MetaPreview(id: ser.id, type: ser.type, name: displayTitle, poster: displayPoster, background: ser.background, description: ser.description, releaseInfo: ser.releaseInfo, imdbRating: ser.imdbRating, genres: metaGenres)
                            let metaCountry = (meta["country"] as? String) ?? ""
                            let (defTime, defTz) = inferOriginSchedule(networkNames: tvm?.networkNames ?? (metaCountry.isEmpty ? [] : [metaCountry]))
                            let useTime = tvm?.scheduleTime ?? defTime
                            let useTz = tvm?.originTimezone ?? defTz
                            for v in videos {
                                guard let relRaw = v["released"] as? String, relRaw.count >= 10 else { continue }
                                let rel = String(relRaw.prefix(10))
                                let sNum = v["season"] as? Int ?? 1
                                let eNum = v["episode"] as? Int ?? 1
                                if sNum <= 0 || eNum <= 0 { continue }
                                let code = String(format: "S%02dE%02d", sNum, eNum)
                                let tvmEp = tvm?.episodesByCode[code]
                                let (pDate, pTime) = tvmEp.map { ($0.parisDateIso, $0.parisTime) }
                                    ?? parisDateTimeFromIso(relRaw)
                                    ?? convertOriginToParis(airDateIso: rel, originTimeHm: useTime, originTzId: useTz)
                                guard let rd = parseIsoDate(pDate), rd >= recentCutoff else { continue }
                                let rawT = ((v["title"] as? String)?.nilIfEmpty ?? (v["name"] as? String)?.nilIfEmpty ?? tvmEp?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                let epT = (!rawT.isEmpty && StremioClient.needsFrenchTranslation(rawT)) ? await StremioClient.shared.translateToFrench(rawT) : rawT
                                let rawOv = ((v["overview"] as? String)?.nilIfEmpty ?? tvmEp?.summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                let ov = (!rawOv.isEmpty && StremioClient.needsFrenchTranslation(rawOv)) ? await StremioClient.shared.translateToFrench(rawOv) : rawOv
                                await collector.add(
                                    CalendarEntry(id: "efep_\(baseId)_\(code)", kind: "episode", dateIso: pDate, airTime: pTime, title: displayTitle, subtitle: epT.isEmpty ? code : "\(code) • \(epT)", episodeCode: code, overview: ov.nilIfEmpty, poster: displayPoster, isFollowed: true, isRecommended: true, preview: showPreview),
                                    cutoff: recentCutoff, maxF: maxFuture, kidsOnly: kidsMode
                                )
                                addedFromTmdbOrMeta += 1
                            }
                        }
                    }

                    // Complément TVMaze complet : ajoute TOUS les épisodes planifiés restants (ex. Les Simpson / Les Griffin jusqu'à fin de saison & saison suivante !)
                    if let tvm {
                        for ep in tvm.allFutureEpisodes {
                            let epT = (!ep.name.isEmpty && StremioClient.needsFrenchTranslation(ep.name)) ? await StremioClient.shared.translateToFrench(ep.name) : ep.name
                            let rawOv = ep.summary ?? ""
                            let ov = (!rawOv.isEmpty && StremioClient.needsFrenchTranslation(rawOv)) ? await StremioClient.shared.translateToFrench(rawOv) : rawOv
                            await collector.add(
                                CalendarEntry(id: "tvm_\(baseId)_\(ep.code)", kind: "episode", dateIso: ep.parisDateIso, airTime: ep.parisTime, title: displayTitle, subtitle: epT.isEmpty ? ep.code : "\(ep.code) • \(epT)", episodeCode: ep.code, overview: ov.nilIfEmpty, poster: displayPoster, isFollowed: true, isRecommended: true, preview: showPreview),
                                cutoff: recentCutoff, maxF: maxFuture, kidsOnly: kidsMode
                            )
                        }
                    }
                }
            }

            // 1b) Films suivis (Ma liste + Reprendre la lecture) : date de sortie officielle + suites de saga !
            var uniqMovies: [MetaPreview] = []
            var seenMov = Set<String>()
            for m in followedMovies {
                let b = m.id.components(separatedBy: ":").first ?? m.id
                if seenMov.insert(b).inserted { uniqMovies.append(m) }
                if uniqMovies.count >= 16 { break }
            }
            for mov in uniqMovies {
                group.addTask {
                    let baseId = mov.id.components(separatedBy: ":").first ?? mov.id
                    if let key {
                        var tid: Int? = baseId.lowercased().hasPrefix("tmdb:") ? Int(baseId.dropFirst(5)) : nil
                        if tid == nil && baseId.hasPrefix("tt") {
                            let enc = baseId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? baseId
                            if let txt = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/find/\(enc)?api_key=\(key)&external_source=imdb_id&language=fr-FR"),
                               let d = txt.data(using: .utf8),
                               let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                               let mr = (root["movie_results"] as? [[String: Any]])?.first {
                                tid = mr["id"] as? Int
                            }
                        }
                        if let tid,
                           let txt = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/movie/\(tid)?api_key=\(key)&language=fr-FR"),
                           let d = txt.data(using: .utf8),
                           let mv = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                            let title = ((mv["title"] as? String)?.nilIfEmpty ?? mov.name).trimmingCharacters(in: .whitespacesAndNewlines)
                            let poster = (mv["poster_path"] as? String)?.nilIfEmpty.map { "https://image.tmdb.org/t/p/w500\($0)" } ?? mov.poster
                            let bg = (mv["backdrop_path"] as? String)?.nilIfEmpty.map { "https://image.tmdb.org/t/p/w1280\($0)" } ?? mov.background
                            let ov = ((mv["overview"] as? String)?.nilIfEmpty ?? mov.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            if let relRaw = mv["release_date"] as? String, relRaw.count >= 10 {
                                let rel = String(relRaw.prefix(10))
                                if let rd = parseIsoDate(rel), rd >= recentCutoff {
                                    let prev = MetaPreview(id: mov.id, type: "movie", name: title, poster: poster, background: bg, description: ov.nilIfEmpty, releaseInfo: String(rel.prefix(4)), imdbRating: mov.imdbRating, genres: mov.genres)
                                    await collector.add(
                                        CalendarEntry(id: "fmov_\(tid)", kind: "movie", dateIso: rel, airTime: nil, title: title, subtitle: "Sortie officielle • Suivi", episodeCode: nil, overview: ov.nilIfEmpty, poster: poster, isFollowed: true, isRecommended: true, preview: prev),
                                        cutoff: recentCutoff, maxF: maxFuture, kidsOnly: kidsMode
                                    )
                                }
                            }
                            if let colObj = mv["belongs_to_collection"] as? [String: Any], let colId = colObj["id"] as? Int,
                               let cTxt = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/collection/\(colId)?api_key=\(key)&language=fr-FR"),
                               let cd = cTxt.data(using: .utf8),
                               let cRoot = try? JSONSerialization.jsonObject(with: cd) as? [String: Any],
                               let parts = cRoot["parts"] as? [[String: Any]] {
                                for part in parts {
                                    guard let pid = part["id"] as? Int, pid != tid,
                                          let pRelRaw = part["release_date"] as? String, pRelRaw.count >= 10 else { continue }
                                    let pRel = String(pRelRaw.prefix(10))
                                    guard let pd = parseIsoDate(pRel), pd >= recentCutoff else { continue }
                                    let pTitle = ((part["title"] as? String)?.nilIfEmpty ?? (part["original_title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !pTitle.isEmpty else { continue }
                                    let pPoster = (part["poster_path"] as? String)?.nilIfEmpty.map { "https://image.tmdb.org/t/p/w500\($0)" }
                                    let pBg = (part["backdrop_path"] as? String)?.nilIfEmpty.map { "https://image.tmdb.org/t/p/w1280\($0)" }
                                    let pOv = (part["overview"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                    let prev = MetaPreview(id: "tmdb:\(pid)", type: "movie", name: pTitle, poster: pPoster, background: pBg, description: pOv.nilIfEmpty, releaseInfo: String(pRel.prefix(4)), imdbRating: nil, genres: nil)
                                    await collector.add(
                                        CalendarEntry(id: "fcol_\(pid)", kind: "movie", dateIso: pRel, airTime: nil, title: pTitle, subtitle: "Suite de \(title)", episodeCode: nil, overview: pOv.nilIfEmpty, poster: pPoster, isFollowed: true, isRecommended: true, preview: prev),
                                        cutoff: recentCutoff, maxF: maxFuture, kidsOnly: kidsMode
                                    )
                                }
                            }
                        }
                    } else if baseId.hasPrefix("tt") || baseId.hasPrefix("tmdb:") {
                        let enc = baseId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? baseId
                        if let txt = await StremioClient.shared.fetchRawString("\(publicTmdbFr)/meta/movie/\(enc).json"),
                           let d = txt.data(using: .utf8),
                           let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                           let meta = root["meta"] as? [String: Any],
                           let relRaw = meta["released"] as? String, relRaw.count >= 10 {
                            let rel = String(relRaw.prefix(10))
                            if let rd = parseIsoDate(rel), rd >= recentCutoff {
                                let title = ((meta["name"] as? String)?.nilIfEmpty ?? mov.name).trimmingCharacters(in: .whitespacesAndNewlines)
                                let poster = (meta["poster"] as? String)?.hasPrefix("http") == true ? (meta["poster"] as? String) : mov.poster
                                let ov = (meta["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                let prev = MetaPreview(id: mov.id, type: "movie", name: title, poster: poster, background: mov.background, description: ov.nilIfEmpty, releaseInfo: String(rel.prefix(4)), imdbRating: mov.imdbRating, genres: mov.genres)
                                await collector.add(
                                    CalendarEntry(id: "efmov_\(baseId)", kind: "movie", dateIso: rel, airTime: nil, title: title, subtitle: "Sortie officielle • Suivi", episodeCode: nil, overview: ov.nilIfEmpty, poster: poster, isFollowed: true, isRecommended: true, preview: prev),
                                    cutoff: recentCutoff, maxF: maxFuture, kidsOnly: kidsMode
                                )
                            }
                        }
                    }
                }
            }

            // 2) Films annoncés / sorties cinéma en France
            group.addTask {
                if let key {
                    let urls = [
                        "https://api.themoviedb.org/3/movie/upcoming?api_key=\(key)&language=fr-FR&region=FR&page=1",
                        "https://api.themoviedb.org/3/movie/upcoming?api_key=\(key)&language=fr-FR&region=FR&page=2",
                        "https://api.themoviedb.org/3/discover/movie?api_key=\(key)&language=fr-FR&region=FR&primary_release_date.gte=\(todayIsoString())&sort_by=popularity.desc&page=1"
                    ]
                    for u in urls {
                        guard let txt = await StremioClient.shared.fetchRawString(u),
                              let d = txt.data(using: .utf8),
                              let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                              let arr = root["results"] as? [[String: Any]] else { continue }
                        for o in arr {
                            guard let relRaw = o["release_date"] as? String, relRaw.count >= 10 else { continue }
                            let rel = String(relRaw.prefix(10))
                            guard let rd = parseIsoDate(rel), rd >= recentCutoff,
                                  let tid = o["id"] as? Int, tid > 0 else { continue }
                            let title = ((o["title"] as? String)?.nilIfEmpty ?? (o["original_title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !title.isEmpty else { continue }
                            let poster = (o["poster_path"] as? String)?.nilIfEmpty.map { "https://image.tmdb.org/t/p/w500\($0)" }
                            let bg = (o["backdrop_path"] as? String)?.nilIfEmpty.map { "https://image.tmdb.org/t/p/w1280\($0)" }
                            let rawOv = (o["overview"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            let ov = (!rawOv.isEmpty && StremioClient.needsFrenchTranslation(rawOv)) ? await StremioClient.shared.translateToFrench(rawOv) : rawOv
                            let idStr = "tmdb:\(tid)"
                            let isFol = followedIds.contains(idStr.lowercased()) || followedNames.contains(title.lowercased())
                            let gIds = (o["genre_ids"] as? [Int]) ?? []
                            let gNames = gIds.compactMap { StremioClient.tmdbGenreNameFr($0) }
                            let isRec = isFol || matchesUserTaste(genres: gNames, genreWeights: genreWeights)
                            let prev = MetaPreview(id: idStr, type: "movie", name: title, poster: poster, background: bg, description: ov.nilIfEmpty, releaseInfo: String(rel.prefix(4)), imdbRating: nil, genres: gNames.isEmpty ? nil : gNames)
                            await collector.add(
                                CalendarEntry(id: "mov_\(tid)", kind: "movie", dateIso: rel, airTime: nil, title: title, subtitle: "Sortie cinéma en France", episodeCode: nil, overview: ov.nilIfEmpty, poster: poster, isFollowed: isFol, isRecommended: isRec, preview: prev),
                                cutoff: recentCutoff, maxF: maxFuture, kidsOnly: kidsMode
                            )
                        }
                    }
                }

                // Secours 100 % gratuit TMDB Elfhosted FR (sans clé API)
                if await collector.movieCount() < 8 {
                    let yNow = Calendar.current.component(.year, from: Date())
                    let catUrls = [
                        "\(publicTmdbFr)/catalog/movie/tmdb.latest.json",
                        "\(publicTmdbFr)/catalog/movie/tmdb.year/genre=\(yNow).json",
                        "\(publicTmdbFr)/catalog/movie/tmdb.year/genre=\(yNow + 1).json"
                    ]
                    var cands: [(String, String?)] = []
                    var seenC = Set<String>()
                    for u in catUrls {
                        guard let txt = await StremioClient.shared.fetchRawString(u),
                              let d = txt.data(using: .utf8),
                              let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                              let metas = root["metas"] as? [[String: Any]] else { continue }
                        for m in metas {
                            guard let id = m["id"] as? String, !id.isEmpty, id != "tmdb:no-content", seenC.insert(id).inserted else { continue }
                            cands.append((id, m["poster"] as? String))
                        }
                    }
                    await withTaskGroup(of: Void.self) { mg in
                        for (cid, fallbackPoster) in cands.prefix(20) {
                            mg.addTask {
                                let enc = cid.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cid
                                guard let txt = await StremioClient.shared.fetchRawString("\(publicTmdbFr)/meta/movie/\(enc).json"),
                                      let d = txt.data(using: .utf8),
                                      let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                                      let meta = root["meta"] as? [String: Any],
                                      let relRaw = meta["released"] as? String, relRaw.count >= 10 else { return }
                                let rel = String(relRaw.prefix(10))
                                guard let rd = parseIsoDate(rel), rd >= recentCutoff else { return }
                                let title = (meta["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !title.isEmpty else { return }
                                let poster = (meta["poster"] as? String)?.hasPrefix("http") == true ? (meta["poster"] as? String) : fallbackPoster
                                let bg = (meta["background"] as? String)?.hasPrefix("http") == true ? (meta["background"] as? String) : nil
                                let rawOv = (meta["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                let ov = (!rawOv.isEmpty && StremioClient.needsFrenchTranslation(rawOv)) ? await StremioClient.shared.translateToFrench(rawOv) : rawOv
                                let imdb = (meta["imdb_id"] as? String)?.hasPrefix("tt") == true ? (meta["imdb_id"] as? String) : nil
                                let finalId = imdb ?? cid
                                let isFol = followedIds.contains(finalId.lowercased()) || followedIds.contains(cid.lowercased()) || followedNames.contains(title.lowercased())
                                let mGenres = meta["genres"] as? [String]
                                let isRec = isFol || matchesUserTaste(genres: mGenres, genreWeights: genreWeights)
                                let prev = MetaPreview(id: finalId, type: "movie", name: title, poster: poster, background: bg, description: ov.nilIfEmpty, releaseInfo: String(rel.prefix(4)), imdbRating: nil, genres: mGenres)
                                await collector.add(
                                    CalendarEntry(id: "emov_\(cid)", kind: "movie", dateIso: rel, airTime: nil, title: title, subtitle: "Sortie cinéma", episodeCode: nil, overview: ov.nilIfEmpty, poster: poster, isFollowed: isFol, isRecommended: isRec, preview: prev),
                                    cutoff: recentCutoff, maxF: maxFuture, kidsOnly: kidsMode
                                )
                            }
                        }
                    }
                }
            }

            // 3) Nouveautés séries avec épisodes à venir
            group.addTask {
                guard let txt = await StremioClient.shared.fetchRawString("\(publicTmdbFr)/catalog/series/tmdb.latest.json"),
                      let d = txt.data(using: .utf8),
                      let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      let metas = root["metas"] as? [[String: Any]] else { return }
                await withTaskGroup(of: Void.self) { sg in
                    for m in metas.prefix(10) {
                        guard let cid = m["id"] as? String, !cid.isEmpty, cid != "tmdb:no-content" else { continue }
                        let fbPoster = m["poster"] as? String
                        sg.addTask {
                            let enc = cid.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cid
                            guard let mTxt = await StremioClient.shared.fetchRawString("\(publicTmdbFr)/meta/series/\(enc).json"),
                                  let md = mTxt.data(using: .utf8),
                                  let mRoot = try? JSONSerialization.jsonObject(with: md) as? [String: Any],
                                  let meta = mRoot["meta"] as? [String: Any],
                                  let videos = meta["videos"] as? [[String: Any]] else { return }
                            let sName = (meta["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !sName.isEmpty else { return }
                            let poster = (meta["poster"] as? String)?.hasPrefix("http") == true ? (meta["poster"] as? String) : fbPoster
                            let imdb = (meta["imdb_id"] as? String)?.hasPrefix("tt") == true ? (meta["imdb_id"] as? String) : nil
                            let finalId = imdb ?? cid
                            let isFol = followedIds.contains(finalId.lowercased()) || followedIds.contains(cid.lowercased()) || followedNames.contains(sName.lowercased())
                            let tvmTrend = await fetchTvMazeSchedule(imdbId: imdb, showName: sName, recentCutoff: today)
                            let metaCountry = (meta["country"] as? String) ?? ""
                            let (defTime, defTz) = inferOriginSchedule(networkNames: tvmTrend?.networkNames ?? (metaCountry.isEmpty ? [] : [metaCountry]))
                            let useTime = tvmTrend?.scheduleTime ?? defTime
                            let useTz = tvmTrend?.originTimezone ?? defTz
                            var added = 0
                            for v in videos {
                                guard let relRaw = v["released"] as? String, relRaw.count >= 10 else { continue }
                                let rel = String(relRaw.prefix(10))
                                let sNum = v["season"] as? Int ?? 1
                                let eNum = v["episode"] as? Int ?? 1
                                if sNum <= 0 || eNum <= 0 { continue }
                                let code = String(format: "S%02dE%02d", sNum, eNum)
                                let tvmEp = tvmTrend?.episodesByCode[code]
                                let (pDate, pTime) = tvmEp.map { ($0.parisDateIso, $0.parisTime) }
                                    ?? parisDateTimeFromIso(relRaw)
                                    ?? convertOriginToParis(airDateIso: rel, originTimeHm: useTime, originTzId: useTz)
                                guard let rd = parseIsoDate(pDate), rd >= today else { continue }
                                let rawT = ((v["title"] as? String)?.nilIfEmpty ?? (v["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                let epT = (!rawT.isEmpty && StremioClient.needsFrenchTranslation(rawT)) ? await StremioClient.shared.translateToFrench(rawT) : rawT
                                let sGenres = meta["genres"] as? [String]
                                let isRec = isFol || matchesUserTaste(genres: sGenres, genreWeights: genreWeights)
                                let prev = MetaPreview(id: finalId, type: "series", name: sName, poster: poster, background: meta["background"] as? String, description: meta["description"] as? String, releaseInfo: nil, imdbRating: nil, genres: sGenres)
                                await collector.add(
                                    CalendarEntry(id: "tep_\(cid)_\(code)", kind: "episode", dateIso: pDate, airTime: pTime, title: sName, subtitle: epT.isEmpty ? code : "\(code) • \(epT)", episodeCode: code, overview: (v["overview"] as? String)?.nilIfEmpty, poster: poster, isFollowed: isFol, isRecommended: isRec, preview: prev),
                                    cutoff: recentCutoff, maxF: maxFuture, kidsOnly: kidsMode
                                )
                                added += 1
                                if !isFol && added >= 4 { break }
                            }
                        }
                    }
                }
            }
        }

        let all = await collector.all()
        return all.sorted { a, b in
            let da = parseIsoDate(a.dateIso) ?? Date.distantFuture
            let db = parseIsoDate(b.dateIso) ?? Date.distantFuture
            let pastA = da < today
            let pastB = db < today
            if pastA != pastB { return !pastA }
            if da != db { return da < db }
            let ta = (a.airTime ?? "99:99").replacingOccurrences(of: "h", with: ":")
            let tb = (b.airTime ?? "99:99").replacingOccurrences(of: "h", with: ":")
            if ta != tb { return ta < tb }
            if a.isFollowed != b.isFollowed { return a.isFollowed }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
    }

    private static func resolveTmdbTvId(baseId: String, apiKey: String) async -> Int? {
        if baseId.lowercased().hasPrefix("tmdb:") { return Int(baseId.dropFirst(5)) }
        guard baseId.hasPrefix("tt"),
              let txt = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/find/\(baseId)?api_key=\(apiKey)&external_source=imdb_id&language=fr-FR"),
              let d = txt.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let arr = obj["tv_results"] as? [[String: Any]],
              let id = arr.first?["id"] as? Int, id > 0 else { return nil }
        return id
    }
}

private extension String {
    var nilIfEmpty: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

struct CalendarView: View {
    @EnvironmentObject var appState: AppState
    @State private var filter: String = "all" // all | followed | episode | movie
    #if os(tvOS)
    @FocusState private var focusedCalEntryId: String?
    @State private var lastCalEntryId: String? = nil
    #endif

    private var isTV: Bool {
        #if os(tvOS)
        return true
        #else
        return false
        #endif
    }

    private var allEntries: [CalendarEntry] { appState.calendarEntries }
    private var followedCount: Int { allEntries.filter(\.isFollowed).count }
    private var forYouCount: Int { allEntries.filter(\.isRecommended).count }
    private var epCount: Int { allEntries.filter { $0.kind == "episode" }.count }
    private var movCount: Int { allEntries.filter { $0.kind == "movie" }.count }

    private var visibleEntries: [CalendarEntry] {
        switch filter {
        case "followed": return allEntries.filter(\.isFollowed)
        case "foryou": return allEntries.filter(\.isRecommended)
        case "episode": return allEntries.filter { $0.kind == "episode" }
        case "movie": return allEntries.filter { $0.kind == "movie" }
        default: return allEntries
        }
    }

    private var groupedDates: [(String, [CalendarEntry])] {
        var order: [String] = []
        var map: [String: [CalendarEntry]] = [:]
        for e in visibleEntries {
            if map[e.dateIso] == nil { order.append(e.dateIso) }
            map[e.dateIso, default: []].append(e)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    var body: some View {
        #if os(tvOS)
        contentBody
        #else
        NavigationStack {
            contentBody
                .navigationTitle("Calendrier")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        TopBarProfileButton(compact: true)
                    }
                }
        }
        #endif
    }

    private var contentBody: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    HStack(spacing: 10) {
                        Text("Calendrier des sorties")
                            .font(isTV ? .title3.weight(.black) : .headline.weight(.black))
                            .foregroundStyle(.white)
                        if isTV {
                            Text("• Séries suivies & cinéma (heure FR)")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.62))
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button {
                        Task { await appState.refreshCalendar(force: true) }
                    } label: {
                        Label(appState.isLoadingCalendar ? "Mise à jour..." : "Actualiser", systemImage: "arrow.clockwise")
                            .font(.caption.bold())
                    }
                    #if os(tvOS)
                    .buttonStyle(PirateFlixFocusPillButtonStyle(horizontalPadding: 14, verticalPadding: 7))
                    #else
                    .buttonStyle(.bordered)
                    .tint(.white.opacity(0.85))
                    #endif
                }
                .padding(.horizontal, isTV ? 36 : 16)
                .padding(.top, isTV ? 10 : 6)

                #if os(tvOS)
                HStack(spacing: 8) {
                    filterPill(id: "all", label: "Tout (\(allEntries.count))", icon: "calendar")
                    filterPill(id: "followed", label: "Mes suivis (\(followedCount))", icon: "star.fill")
                    filterPill(id: "foryou", label: "Pour vous (\(forYouCount))", icon: "sparkles")
                    filterPill(id: "episode", label: "Séries (\(epCount))", icon: "tv")
                    filterPill(id: "movie", label: "Films cinéma (\(movCount))", icon: "film")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 2)
                .focusSection()
                #else
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filterPill(id: "all", label: "Tout (\(allEntries.count))", icon: "calendar")
                        filterPill(id: "followed", label: "Mes suivis (\(followedCount))", icon: "star.fill")
                        filterPill(id: "foryou", label: "Pour vous (\(forYouCount))", icon: "sparkles")
                        filterPill(id: "episode", label: "Séries (\(epCount))", icon: "tv")
                        filterPill(id: "movie", label: "Films cinéma (\(movCount))", icon: "film")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 2)
                }
                #endif

                if appState.isLoadingCalendar && allEntries.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        ProgressView().tint(.red)
                        Text("Chargement du calendrier des séries et sorties cinéma...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer()
                } else if visibleEntries.isEmpty {
                    Spacer()
                    Text(
                        filter == "followed"
                        ? "Aucun prochain épisode ou film détecté pour vos séries/films suivis (historique & Ma liste)."
                        : (filter == "foryou"
                            ? "Aucune sortie personnalisée pour l'instant. Regardez, ajoutez à Ma liste ou aimez des titres pour affiner vos goûts."
                            : "Aucune sortie trouvée pour ce filtre.")
                    )
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                    .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                Color.clear.frame(height: 1).id("calendar_top")
                                ForEach(Array(visibleEntries.enumerated()), id: \.element.id) { idx, entry in
                                    let showHeader = (idx == 0 || visibleEntries[idx - 1].dateIso != entry.dateIso)
                                    VStack(alignment: .leading, spacing: 6) {
                                        if showHeader {
                                            HStack(spacing: 8) {
                                                Text(CalendarService.formatFrenchDateHeader(entry.dateIso))
                                                    .font(isTV ? .subheadline.weight(.black) : .caption.weight(.black))
                                                    .foregroundStyle(.white)
                                                let cd = CalendarService.countdownLabel(entry.dateIso)
                                                if !cd.isEmpty {
                                                    Text(cd)
                                                        .font(.caption2.weight(.bold))
                                                        .foregroundStyle(Color(red: 0.99, green: 0.80, blue: 0.80))
                                                        .padding(.horizontal, 8)
                                                        .padding(.vertical, 2)
                                                        .background(Color(red: 0.50, green: 0.11, blue: 0.11))
                                                        .clipShape(Capsule())
                                                }
                                            }
                                            .padding(.top, idx == 0 ? 2 : 8)
                                        }

                                        NavigationLink(destination: DetailView(preview: entry.preview)) {
                                            calendarRowCard(entry)
                                        }
                                        .id(entry.id)
                                        #if os(tvOS)
                                        .focused($focusedCalEntryId, equals: entry.id)
                                        .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 12, scaleOnFocus: 1.015))
                                        #else
                                        .buttonStyle(.plain)
                                        #endif
                                        .contextMenu {
                                            Button {
                                                appState.toggleFavorite(entry.preview)
                                            } label: {
                                                Label(
                                                    appState.isFavorite(entry.preview) ? "Retirer de Ma liste" : "+ Ajouter à Ma liste",
                                                    systemImage: appState.isFavorite(entry.preview) ? "bookmark.slash" : "bookmark.fill"
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, isTV ? 36 : 16)
                            .padding(.bottom, 32)
                        }
                        #if os(tvOS)
                        .focusSection()
                        .onChange(of: focusedCalEntryId) { _, newId in
                            if let newId { lastCalEntryId = newId }
                        }
                        .onAppear {
                            if let lid = lastCalEntryId {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                    focusedCalEntryId = lid
                                }
                            }
                        }
                        #endif
                        .onChange(of: filter) { _, _ in
                            #if os(tvOS)
                            lastCalEntryId = nil
                            #endif
                            proxy.scrollTo("calendar_top", anchor: .top)
                        }
                        .onChange(of: appState.homeScrollToTopNonce) { _, _ in
                            #if os(tvOS)
                            lastCalEntryId = nil
                            #endif
                            withAnimation(.easeOut(duration: 0.25)) {
                                proxy.scrollTo("calendar_top", anchor: .top)
                            }
                        }
                    }
                }
            }
        }
        .task(id: appState.activeProfileId) {
            if appState.calendarEntries.isEmpty && !appState.isLoadingCalendar {
                await appState.refreshCalendar()
            }
        }
    }

    @ViewBuilder
    private func filterPill(id: String, label: String, icon: String) -> some View {
        Button { filter = id } label: {
            Label(label, systemImage: icon).font(.caption.bold())
        }
        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: filter == id, horizontalPadding: 12, verticalPadding: 6))
    }

    @ViewBuilder
    private func calendarRowCard(_ entry: CalendarEntry) -> some View {
        let badgeColor: Color = entry.isFollowed ? AppBrandTheme.accent : (entry.kind == "movie" ? .green : .blue)
        let badgeText: String = {
            if entry.isFollowed { return entry.kind == "episode" ? "★ MA SÉRIE" : "★ MON FILM" }
            return entry.kind == "movie" ? "🎬 CINÉMA" : "📺 SÉRIE"
        }()

        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(red: 0.14, green: 0.15, blue: 0.22))
                CachedAsyncImage(urlString: entry.poster) {
                    Image(systemName: entry.kind == "movie" ? "film" : "tv").foregroundStyle(.white.opacity(0.45))
                }
            }
            .frame(width: isTV ? 48 : 42, height: isTV ? 70 : 60)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(badgeText)
                        .font(.system(size: 10, weight: .black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(badgeColor)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    Text(entry.title)
                        .font(isTV ? .callout.weight(.black) : .subheadline.weight(.black))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                HStack(spacing: 7) {
                    if let sub = entry.subtitle, !sub.isEmpty {
                        Text(sub)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color(red: 0.73, green: 0.90, blue: 0.99))
                            .lineLimit(1)
                    }
                    Text(CalendarService.formatShortFrenchDate(entry.dateIso))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white.opacity(0.88))
                    if entry.kind == "episode", let t = entry.airTime, !t.isEmpty {
                        Text("🕒 \(t)")
                            .font(.caption2.weight(.black))
                            .foregroundStyle(Color(red: 0.99, green: 0.88, blue: 0.28))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(red: 0.17, green: 0.14, blue: 0.03))
                            .overlay(Capsule().stroke(Color(red: 0.98, green: 0.80, blue: 0.08).opacity(0.75), lineWidth: 1))
                            .clipShape(Capsule())
                    }
                    let cd = CalendarService.countdownLabel(entry.dateIso)
                    if !cd.isEmpty {
                        Text(cd)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color(red: 0.99, green: 0.80, blue: 0.80))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color(red: 0.27, green: 0.07, blue: 0.10))
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                }
                if let ov = entry.overview, !ov.isEmpty {
                    Text(ov)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.white.opacity(0.65))
        }
        .padding(.horizontal, isTV ? 12 : 9)
        .padding(.vertical, isTV ? 9 : 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(red: 0.08, green: 0.09, blue: 0.14))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.12), lineWidth: 1))
        )
    }
}
