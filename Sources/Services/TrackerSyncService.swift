import Foundation

enum TrackerProvider: String, Codable, CaseIterable, Identifiable {
    case trakt = "trakt"
    case simkl = "simkl"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .trakt: return "Trakt"
        case .simkl: return "Simkl"
        }
    }
}

struct TrackerQRSession: Equatable {
    let provider: TrackerProvider
    let deviceCode: String
    let userCode: String
    let verificationURI: String
    let qrURL: String
    let intervalSeconds: Int
    let expiresAt: Date
    var isV2Flow: Bool = false
}

struct TraktSession: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var username: String
}

struct SimklSession: Codable, Equatable {
    var accessToken: String
    var username: String
    var refreshToken: String? = nil
    var expiresAt: Date? = nil
}

struct TrackerPlaybackEntry: Sendable {
    let provider: TrackerProvider
    let contentId: String
    let contentType: String
    let title: String
    let season: Int?
    let episode: Int?
    let progressPercent: Double
    let updatedAt: Date
}

struct TrackerWatchlistEntry: Sendable {
    let provider: TrackerProvider
    let contentId: String
    let contentType: String
    let title: String
    let year: String?
}

enum TrackerPollOutcome {
    case pending
    case slowDown
    case approvedTrakt(TraktSession)
    case approvedSimkl(SimklSession)
    case expired
    case denied
    case failed(String)
}

enum TrackerSyncError: LocalizedError {
    case missingCredentials(String)
    case apiError(String)

    var errorDescription: String? {
        switch self {
        case .missingCredentials(let msg): return msg
        case .apiError(let msg): return msg
        }
    }
}

/// Service complet de liaison par QR Code et synchronisation multi-appareils pour Trakt (OAuth Device 2026) et Simkl (PIN OAuth).
/// Supporte films, séries ET animés (IMDb, TMDB, Kitsu, MAL, AniList) + scrobble Play/Pause/Stop + Reprendre la lecture + Ma liste.
final class TrackerSyncService {
    static let shared = TrackerSyncService()

    private let traktAuthBase = "https://auth.trakt.tv"
    private let traktApiBase = "https://api.trakt.tv"
    private let simklApiBase = "https://api.simkl.com"
    private let appVersion: String = {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "3.9.0"
    }()

    private let traktSessionKey = "pinceflix_trakt_session_v1"
    private let simklSessionKey = "pinceflix_simkl_session_v1"

    private let urlSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 18
        cfg.timeoutIntervalForResource = 30
        return URLSession(configuration: cfg)
    }()

    private init() {}

    // MARK: - Persistence (par profil)

    private func scopedKey(_ base: String, profileId: UUID?) -> String {
        guard let id = profileId else { return base }
        return "\(base)_\(id.uuidString)"
    }

    func loadTraktSession(profileId: UUID?) -> TraktSession? {
        let key = scopedKey(traktSessionKey, profileId: profileId)
        if let data = UserDefaults.standard.data(forKey: key),
           let s = try? JSONDecoder().decode(TraktSession.self, from: data) {
            return s
        }
        if let data = UserDefaults.standard.data(forKey: traktSessionKey),
           let s = try? JSONDecoder().decode(TraktSession.self, from: data) {
            return s
        }
        return nil
    }

    func saveTraktSession(_ session: TraktSession?, profileId: UUID?) {
        let key = scopedKey(traktSessionKey, profileId: profileId)
        if let session, let data = try? JSONEncoder().encode(session) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: traktSessionKey)
        }
    }

    func loadSimklSession(profileId: UUID?) -> SimklSession? {
        let key = scopedKey(simklSessionKey, profileId: profileId)
        if let data = UserDefaults.standard.data(forKey: key),
           let s = try? JSONDecoder().decode(SimklSession.self, from: data) {
            return s
        }
        if let data = UserDefaults.standard.data(forKey: simklSessionKey),
           let s = try? JSONDecoder().decode(SimklSession.self, from: data) {
            return s
        }
        return nil
    }

    func saveSimklSession(_ session: SimklSession?, profileId: UUID?) {
        let key = scopedKey(simklSessionKey, profileId: profileId)
        if let session, let data = try? JSONEncoder().encode(session) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: simklSessionKey)
        }
    }

    // MARK: - TRAKT (OAuth Device QR Code — auth.trakt.tv / api.trakt.tv)

    func startTraktDeviceAuth(clientId: String) async throws -> TrackerQRSession {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else {
            throw TrackerSyncError.missingCredentials("Renseignez votre Client ID et Client Secret Trakt (trakt.tv/oauth/applications) ou importez-les via Nuvio.")
        }
        guard let url = URL(string: "\(traktAuthBase)/oauth/device/code") else {
            throw TrackerSyncError.apiError("URL Trakt invalide")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(cid, forHTTPHeaderField: "trakt-api-key")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["client_id": cid])

        let (data, resp) = try await urlSession.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let deviceCode = json["device_code"] as? String, !deviceCode.isEmpty,
              let userCode = json["user_code"] as? String, !userCode.isEmpty else {
            if status == 403 || status == 401 {
                throw TrackerSyncError.apiError("Client ID Trakt refusé (HTTP \(status)). Vérifiez votre clé sur trakt.tv/oauth/applications.")
            }
            throw TrackerSyncError.apiError("Impossible de générer le QR Code Trakt (HTTP \(status)).")
        }

        let verURL = (json["verification_url"] as? String ?? "https://trakt.tv/activate")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let expiresIn = json["expires_in"] as? Int ?? 600
        let interval = max(3, json["interval"] as? Int ?? 5)
        let encodedCode = userCode.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? userCode
        let sep = verURL.contains("?") ? "&" : "?"
        let qrURL = "\(verURL)\(sep)code=\(encodedCode)"

        return TrackerQRSession(
            provider: .trakt,
            deviceCode: deviceCode,
            userCode: userCode,
            verificationURI: verURL,
            qrURL: qrURL,
            intervalSeconds: interval,
            expiresAt: Date().addingTimeInterval(TimeInterval(expiresIn))
        )
    }

    func pollTraktDeviceToken(
        qr: TrackerQRSession,
        clientId: String,
        clientSecret: String,
        profileId: UUID?
    ) async -> TrackerPollOutcome {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        let csec = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty, !csec.isEmpty else {
            return .failed("Client ID et Client Secret Trakt requis.")
        }
        guard Date() < qr.expiresAt else { return .expired }
        guard let url = URL(string: "\(traktAuthBase)/oauth/device/token") else {
            return .failed("URL Trakt invalide")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(cid, forHTTPHeaderField: "trakt-api-key")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "code": qr.deviceCode,
            "client_id": cid,
            "client_secret": csec
        ])

        guard let (data, resp) = try? await urlSession.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode else {
            return .pending
        }

        switch status {
        case 200...299:
            guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let accessToken = json["access_token"] as? String, !accessToken.isEmpty else {
                return .failed("Réponse Trakt incomplète.")
            }
            let refreshToken = json["refresh_token"] as? String ?? ""
            let expiresIn = json["expires_in"] as? Int ?? 7_776_000
            let username = await fetchTraktUsername(accessToken: accessToken, clientId: cid) ?? "Compte Trakt"
            let session = TraktSession(
                accessToken: accessToken,
                refreshToken: refreshToken,
                expiresAt: Date().addingTimeInterval(TimeInterval(max(300, expiresIn - 300))),
                username: username
            )
            saveTraktSession(session, profileId: profileId)
            return .approvedTrakt(session)
        case 400:
            if let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let err = (json["error"] as? String)?.lowercased() {
                if err == "expired_token" { return .expired }
                if err == "access_denied" { return .denied }
                if err == "slow_down" { return .slowDown }
            }
            return .pending
        case 404, 410:
            return .expired
        case 418:
            return .denied
        case 429:
            return .slowDown
        default:
            return .pending
        }
    }

    private func validTraktToken(clientId: String, clientSecret: String, profileId: UUID?) async -> String? {
        guard var sess = loadTraktSession(profileId: profileId) else { return nil }
        if sess.expiresAt > Date().addingTimeInterval(120) {
            return sess.accessToken
        }
        guard !sess.refreshToken.isEmpty,
              let url = URL(string: "\(traktAuthBase)/oauth/token") else {
            return sess.accessToken
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(clientId, forHTTPHeaderField: "trakt-api-key")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "refresh_token": sess.refreshToken,
            "client_id": clientId,
            "client_secret": clientSecret,
            "redirect_uri": "urn:ietf:wg:oauth:2.0:oob",
            "grant_type": "refresh_token"
        ])
        guard let (data, resp) = try? await urlSession.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let newAccess = json["access_token"] as? String, !newAccess.isEmpty else {
            return sess.accessToken
        }
        sess.accessToken = newAccess
        if let newRef = json["refresh_token"] as? String, !newRef.isEmpty {
            sess.refreshToken = newRef
        }
        let ttl = json["expires_in"] as? Int ?? 7_776_000
        sess.expiresAt = Date().addingTimeInterval(TimeInterval(max(300, ttl - 300)))
        saveTraktSession(sess, profileId: profileId)
        return sess.accessToken
    }

    private func fetchTraktUsername(accessToken: String, clientId: String) async -> String? {
        guard let url = URL(string: "\(traktApiBase)/users/settings") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(clientId, forHTTPHeaderField: "trakt-api-key")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await urlSession.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let user = json["user"] as? [String: Any] else {
            return nil
        }
        let name = (user["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = (user["username"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let u = username, !u.isEmpty { return u }
        if let n = name, !n.isEmpty { return n }
        return nil
    }

    func pullTraktPlayback(clientId: String, clientSecret: String, profileId: UUID?) async -> [TrackerPlaybackEntry] {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty,
              let token = await validTraktToken(clientId: cid, clientSecret: clientSecret, profileId: profileId),
              let url = URL(string: "\(traktApiBase)/sync/playback?limit=40") else {
            return []
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(cid, forHTTPHeaderField: "trakt-api-key")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await urlSession.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return []
        }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoNoFrac = ISO8601DateFormatter()

        var entries: [TrackerPlaybackEntry] = []
        for row in arr {
            let pct = (row["progress"] as? Double) ?? Double(row["progress"] as? Int ?? 0)
            guard pct >= 1.0 && pct < 94.0 else { continue }
            let pausedStr = row["paused_at"] as? String ?? ""
            let updatedAt = iso.date(from: pausedStr) ?? isoNoFrac.date(from: pausedStr) ?? Date()
            let rowType = (row["type"] as? String ?? "").lowercased()

            if rowType == "movie", let movie = row["movie"] as? [String: Any],
               let cidVal = extractPreferredContentId(from: movie["ids"] as? [String: Any]) {
                entries.append(TrackerPlaybackEntry(
                    provider: .trakt,
                    contentId: cidVal,
                    contentType: "movie",
                    title: movie["title"] as? String ?? cidVal,
                    season: nil,
                    episode: nil,
                    progressPercent: pct,
                    updatedAt: updatedAt
                ))
            } else if rowType == "episode",
                      let show = row["show"] as? [String: Any],
                      let ep = row["episode"] as? [String: Any],
                      let cidVal = extractPreferredContentId(from: show["ids"] as? [String: Any]) {
                entries.append(TrackerPlaybackEntry(
                    provider: .trakt,
                    contentId: cidVal,
                    contentType: "series",
                    title: show["title"] as? String ?? cidVal,
                    season: ep["season"] as? Int,
                    episode: ep["number"] as? Int,
                    progressPercent: pct,
                    updatedAt: updatedAt
                ))
            }
        }
        return entries
    }

    func pullTraktWatchlist(clientId: String, clientSecret: String, profileId: UUID?) async -> [TrackerWatchlistEntry] {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty,
              let token = await validTraktToken(clientId: cid, clientSecret: clientSecret, profileId: profileId),
              let url = URL(string: "\(traktApiBase)/sync/watchlist") else {
            return []
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(cid, forHTTPHeaderField: "trakt-api-key")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await urlSession.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return []
        }

        var entries: [TrackerWatchlistEntry] = []
        for row in arr {
            let rowType = (row["type"] as? String ?? "").lowercased()
            if rowType == "movie", let m = row["movie"] as? [String: Any],
               let cidVal = extractPreferredContentId(from: m["ids"] as? [String: Any]) {
                let yr = (m["year"] as? Int).map(String.init)
                entries.append(TrackerWatchlistEntry(
                    provider: .trakt,
                    contentId: cidVal,
                    contentType: "movie",
                    title: m["title"] as? String ?? cidVal,
                    year: yr
                ))
            } else if rowType == "show", let s = row["show"] as? [String: Any],
                      let cidVal = extractPreferredContentId(from: s["ids"] as? [String: Any]) {
                let yr = (s["year"] as? Int).map(String.init)
                entries.append(TrackerWatchlistEntry(
                    provider: .trakt,
                    contentId: cidVal,
                    contentType: "series",
                    title: s["title"] as? String ?? cidVal,
                    year: yr
                ))
            }
        }
        return entries
    }

    func scrobbleTrakt(
        action: String,
        item: MetaPreview,
        episodeId: String?,
        progressPercent: Double,
        clientId: String,
        clientSecret: String,
        profileId: UUID?
    ) async {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty,
              let token = await validTraktToken(clientId: cid, clientSecret: clientSecret, profileId: profileId),
              let url = URL(string: "\(traktApiBase)/scrobble/\(action)") else {
            return
        }
        let ids = buildTrackerIds(from: item.id)
        guard !ids.isEmpty else { return }

        var payload: [String: Any] = [
            "progress": max(0.0, min(100.0, (progressPercent * 10.0).rounded() / 10.0)),
            "app_version": appVersion
        ]
        if let se = parseSeasonEpisode(from: episodeId), item.type != "movie" {
            payload["show"] = ["title": item.name, "ids": ids]
            payload["episode"] = ["season": se.season, "number": se.episode]
        } else {
            payload["movie"] = ["title": item.name, "ids": ids]
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(cid, forHTTPHeaderField: "trakt-api-key")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        _ = try? await urlSession.data(for: req)
    }

    func pushTraktWatchlist(
        item: MetaPreview,
        remove: Bool,
        clientId: String,
        clientSecret: String,
        profileId: UUID?
    ) async {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty,
              let token = await validTraktToken(clientId: cid, clientSecret: clientSecret, profileId: profileId),
              let url = URL(string: "\(traktApiBase)/sync/watchlist\(remove ? "/remove" : "")") else {
            return
        }
        let ids = buildTrackerIds(from: item.id)
        guard !ids.isEmpty else { return }
        let key = item.type == "movie" ? "movies" : "shows"
        let payload: [String: Any] = [key: [["title": item.name, "ids": ids]]]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(cid, forHTTPHeaderField: "trakt-api-key")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        _ = try? await urlSession.data(for: req)
    }

    // MARK: - SIMKL (PIN QR Code OAuth — api.simkl.com)

    private func simklURL(path: String, clientId: String, extraQuery: [URLQueryItem] = []) -> URL? {
        var comps = URLComponents(string: "\(simklApiBase)/\(path)")
        var items = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "app-name", value: "pinceflix"),
            URLQueryItem(name: "app-version", value: appVersion)
        ]
        items.append(contentsOf: extraQuery)
        comps?.queryItems = items
        return comps?.url
    }

    private func formEncodedBody(_ params: [String: String]) -> Data? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let s = params.sorted(by: { $0.key < $1.key }).map { k, v in
            let ek = k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k
            let ev = v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v
            return "\(ek)=\(ev)"
        }.joined(separator: "&")
        return s.data(using: .utf8)
    }

    func startSimklPinAuth(clientId: String) async throws -> TrackerQRSession {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else {
            throw TrackerSyncError.missingCredentials("Renseignez votre Client ID Simkl (simkl.com/settings/developer) ou importez-le via Nuvio.")
        }

        // 1) Flux officiel Simkl OAuth 2.0 Device Flow (RFC 8628 — obligatoire pour toutes les apps Simkl 2025/2026)
        if let v2URL = URL(string: "\(simklApiBase)/oauth2/device") {
            var v2Req = URLRequest(url: v2URL)
            v2Req.httpMethod = "POST"
            v2Req.cachePolicy = .reloadIgnoringLocalCacheData
            v2Req.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
            v2Req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            v2Req.setValue("application/json", forHTTPHeaderField: "Accept")
            v2Req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")
            v2Req.httpBody = formEncodedBody([
                "client_id": cid,
                "scope": "media:read media:write"
            ])

            if let (v2Data, v2Resp) = try? await urlSession.data(for: v2Req) {
                let v2Status = (v2Resp as? HTTPURLResponse)?.statusCode ?? 0
                if (200...299).contains(v2Status),
                   let json = (try? JSONSerialization.jsonObject(with: v2Data)) as? [String: Any],
                   let userCode = json["user_code"] as? String, !userCode.isEmpty {
                    let deviceCode = (json["device_code"] as? String) ?? userCode
                    let verURL = (json["verification_uri"] as? String ?? json["verification_url"] as? String ?? "https://simkl.com/pin")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let completeURI = (json["verification_uri_complete"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let expiresIn = json["expires_in"] as? Int ?? 900
                    let interval = max(5, json["interval"] as? Int ?? 5)
                    let encodedCode = userCode.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? userCode
                    let sep = verURL.contains("?") ? "&" : "?"
                    let qrURL = (completeURI?.isEmpty == false) ? completeURI! : "\(verURL)\(sep)code=\(encodedCode)"
                    return TrackerQRSession(
                        provider: .simkl,
                        deviceCode: deviceCode,
                        userCode: userCode,
                        verificationURI: verURL,
                        qrURL: qrURL,
                        intervalSeconds: interval,
                        expiresAt: Date().addingTimeInterval(TimeInterval(expiresIn)),
                        isV2Flow: true
                    )
                }
            }
        }

        // 2) Repli automatique vers le flux Simkl PIN V1 pour les anciens Client ID Simkl
        guard let url = simklURL(
            path: "oauth/pin",
            clientId: cid,
            extraQuery: [URLQueryItem(name: "redirect", value: "urn:ietf:wg:oauth:2.0:oob")]
        ) else {
            throw TrackerSyncError.apiError("URL Simkl invalide")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await urlSession.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let userCode = json["user_code"] as? String, !userCode.isEmpty else {
            if status == 401 || status == 403 || status == 412 {
                throw TrackerSyncError.apiError("Client ID Simkl refusé (HTTP \(status)). Vérifiez votre clé sur simkl.com/settings/developer (activez Device/PIN OAuth).")
            }
            throw TrackerSyncError.apiError("Impossible de générer le QR Code Simkl (HTTP \(status)).")
        }

        let deviceCode = (json["device_code"] as? String) ?? userCode
        let verURL = (json["verification_url"] as? String ?? json["verification_uri"] as? String ?? "https://simkl.com/pin")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let expiresIn = json["expires_in"] as? Int ?? 900
        let interval = max(4, json["interval"] as? Int ?? 5)
        let encodedCode = userCode.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? userCode
        let sep = verURL.contains("?") ? "&" : "?"
        let qrURL = "\(verURL)\(sep)code=\(encodedCode)"

        return TrackerQRSession(
            provider: .simkl,
            deviceCode: deviceCode,
            userCode: userCode,
            verificationURI: verURL,
            qrURL: qrURL,
            intervalSeconds: interval,
            expiresAt: Date().addingTimeInterval(TimeInterval(expiresIn)),
            isV2Flow: false
        )
    }

    func pollSimklPinToken(qr: TrackerQRSession, clientId: String, profileId: UUID?) async -> TrackerPollOutcome {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else { return .failed("Client ID Simkl requis.") }
        guard Date() < qr.expiresAt else { return .expired }

        if qr.isV2Flow {
            guard let url = URL(string: "\(simklApiBase)/oauth2/token") else {
                return .failed("URL Simkl OAuth2 invalide")
            }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")
            req.httpBody = formEncodedBody([
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                "client_id": cid,
                "device_code": qr.deviceCode
            ])

            guard let (data, resp) = try? await urlSession.data(for: req),
                  let status = (resp as? HTTPURLResponse)?.statusCode else {
                return .pending
            }
            if (200...299).contains(status),
               let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let accessToken = json["access_token"] as? String, !accessToken.isEmpty {
                let refreshToken = json["refresh_token"] as? String
                let expiresIn = json["expires_in"] as? Int
                let expDate = expiresIn.map { Date().addingTimeInterval(TimeInterval(max(300, $0 - 300))) }
                let username = await fetchSimklUsername(accessToken: accessToken, clientId: cid) ?? "Compte Simkl"
                let session = SimklSession(accessToken: accessToken, username: username, refreshToken: refreshToken, expiresAt: expDate)
                saveSimklSession(session, profileId: profileId)
                return .approvedSimkl(session)
            }
            if let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let err = (json["error"] as? String)?.lowercased() {
                if err == "authorization_pending" { return .pending }
                if err == "slow_down" { return .slowDown }
                if err == "expired_token" { return .expired }
                if err == "access_denied" { return .denied }
            }
            if status == 429 { return .slowDown }
            return .pending
        }

        let encodedCode = qr.userCode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? qr.userCode
        guard let url = simklURL(path: "oauth/pin/\(encodedCode)", clientId: cid) else {
            return .failed("URL Simkl invalide")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await urlSession.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode else {
            return .pending
        }
        guard (200...299).contains(status),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            if status == 429 { return .slowDown }
            return .pending
        }

        let res = (json["result"] as? String ?? "").uppercased()
        if res == "OK", let accessToken = json["access_token"] as? String, !accessToken.isEmpty {
            let username = await fetchSimklUsername(accessToken: accessToken, clientId: cid) ?? "Compte Simkl"
            let session = SimklSession(accessToken: accessToken, username: username)
            saveSimklSession(session, profileId: profileId)
            return .approvedSimkl(session)
        }
        let msg = (json["message"] as? String ?? "").lowercased()
        if msg.contains("expired") || msg.contains("not found") || msg.contains("invalid") {
            return .expired
        }
        return .pending
    }

    private func validSimklToken(clientId: String, profileId: UUID?) async -> String? {
        guard var sess = loadSimklSession(profileId: profileId) else { return nil }
        if let exp = sess.expiresAt, exp <= Date().addingTimeInterval(120),
           let refresh = sess.refreshToken, !refresh.isEmpty,
           let url = URL(string: "\(simklApiBase)/oauth2/token") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")
            req.httpBody = formEncodedBody([
                "grant_type": "refresh_token",
                "client_id": clientId,
                "refresh_token": refresh
            ])
            if let (data, resp) = try? await urlSession.data(for: req),
               let st = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(st),
               let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let newTok = json["access_token"] as? String, !newTok.isEmpty {
                sess.accessToken = newTok
                if let newRef = json["refresh_token"] as? String, !newRef.isEmpty { sess.refreshToken = newRef }
                if let expIn = json["expires_in"] as? Int {
                    sess.expiresAt = Date().addingTimeInterval(TimeInterval(max(300, expIn - 300)))
                }
                saveSimklSession(sess, profileId: profileId)
            }
        }
        return sess.accessToken
    }

    private func fetchSimklUsername(accessToken: String, clientId: String) async -> String? {
        guard let url = simklURL(path: "users/settings", clientId: clientId) else { return nil }
        var req = URLRequest(url: url)
        // Simkl exige POST avec corps JSON `{}` sur /users/settings
        req.httpMethod = "POST"
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(clientId, forHTTPHeaderField: "simkl-api-key")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")
        req.httpBody = Data("{}".utf8)
        guard let (data, resp) = try? await urlSession.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let user = json["user"] as? [String: Any] else {
            return nil
        }
        let name = (user["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (name?.isEmpty == false) ? name : nil
    }

    func pullSimklPlayback(clientId: String, profileId: UUID?) async -> [TrackerPlaybackEntry] {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty,
              let token = await validSimklToken(clientId: cid, profileId: profileId),
              let url = simklURL(path: "sync/playback", clientId: cid) else {
            return []
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(cid, forHTTPHeaderField: "simkl-api-key")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await urlSession.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return []
        }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoNoFrac = ISO8601DateFormatter()

        var entries: [TrackerPlaybackEntry] = []
        for row in arr {
            let pct = (row["progress"] as? Double) ?? Double(row["progress"] as? Int ?? 0)
            guard pct >= 1.0 && pct < 94.0 else { continue }
            let pausedStr = row["paused_at"] as? String ?? ""
            let updatedAt = iso.date(from: pausedStr) ?? isoNoFrac.date(from: pausedStr) ?? Date()
            let rowType = (row["type"] as? String ?? "").lowercased()

            if rowType == "movie", let movie = row["movie"] as? [String: Any],
               let cidVal = extractPreferredContentId(from: movie["ids"] as? [String: Any]) {
                entries.append(TrackerPlaybackEntry(
                    provider: .simkl,
                    contentId: cidVal,
                    contentType: "movie",
                    title: movie["title"] as? String ?? cidVal,
                    season: nil,
                    episode: nil,
                    progressPercent: pct,
                    updatedAt: updatedAt
                ))
            } else if let show = (row["show"] as? [String: Any]) ?? (row["anime"] as? [String: Any]),
                      let ep = row["episode"] as? [String: Any],
                      let cidVal = extractPreferredContentId(from: show["ids"] as? [String: Any]) {
                let sNum = (ep["season"] as? Int) ?? 1
                let eNum = (ep["episode"] as? Int) ?? (ep["number"] as? Int)
                entries.append(TrackerPlaybackEntry(
                    provider: .simkl,
                    contentId: cidVal,
                    contentType: "series",
                    title: show["title"] as? String ?? cidVal,
                    season: sNum,
                    episode: eNum,
                    progressPercent: pct,
                    updatedAt: updatedAt
                ))
            }
        }
        return entries
    }

    func pullSimklWatchlist(clientId: String, profileId: UUID?) async -> [TrackerWatchlistEntry] {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty,
              let sess = loadSimklSession(profileId: profileId),
              let url = simklURL(
                  path: "sync/all-items/plantowatch",
                  clientId: cid,
                  extraQuery: [URLQueryItem(name: "extended", value: "full")]
              ) else {
            return []
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(sess.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(cid, forHTTPHeaderField: "simkl-api-key")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await urlSession.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return []
        }

        var entries: [TrackerWatchlistEntry] = []
        if let movies = root["movies"] as? [[String: Any]] {
            for row in movies {
                guard let m = row["movie"] as? [String: Any],
                      let cidVal = extractPreferredContentId(from: m["ids"] as? [String: Any]) else { continue }
                entries.append(TrackerWatchlistEntry(
                    provider: .simkl,
                    contentId: cidVal,
                    contentType: "movie",
                    title: m["title"] as? String ?? cidVal,
                    year: (m["year"] as? Int).map(String.init)
                ))
            }
        }
        for groupKey in ["shows", "anime"] {
            if let rows = root[groupKey] as? [[String: Any]] {
                for row in rows {
                    guard let s = row["show"] as? [String: Any],
                          let cidVal = extractPreferredContentId(from: s["ids"] as? [String: Any]) else { continue }
                    entries.append(TrackerWatchlistEntry(
                        provider: .simkl,
                        contentId: cidVal,
                        contentType: "series",
                        title: s["title"] as? String ?? cidVal,
                        year: (s["year"] as? Int).map(String.init)
                    ))
                }
            }
        }
        return entries
    }

    func scrobbleSimkl(
        action: String,
        item: MetaPreview,
        episodeId: String?,
        progressPercent: Double,
        clientId: String,
        profileId: UUID?
    ) async {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty,
              let sess = loadSimklSession(profileId: profileId),
              let url = simklURL(path: "scrobble/\(action)", clientId: cid) else {
            return
        }
        let ids = buildTrackerIds(from: item.id)
        guard !ids.isEmpty else { return }

        var payload: [String: Any] = [
            "progress": max(0.0, min(100.0, (progressPercent * 10.0).rounded() / 10.0))
        ]
        if let se = parseSeasonEpisode(from: episodeId), item.type != "movie" {
            payload["show"] = ["title": item.name, "ids": ids]
            payload["episode"] = ["season": se.season, "episode": se.episode]
        } else {
            payload["movie"] = ["title": item.name, "ids": ids]
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(sess.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(cid, forHTTPHeaderField: "simkl-api-key")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        _ = try? await urlSession.data(for: req)
    }

    func pushSimklWatchlist(item: MetaPreview, clientId: String, profileId: UUID?) async {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty,
              let sess = loadSimklSession(profileId: profileId),
              let url = simklURL(path: "sync/add-to-list", clientId: cid) else {
            return
        }
        let ids = buildTrackerIds(from: item.id)
        guard !ids.isEmpty else { return }
        let entry: [String: Any] = ["to": "plantowatch", "title": item.name, "ids": ids]
        let key = item.type == "movie" ? "movies" : "shows"
        let payload: [String: Any] = [key: [entry]]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(sess.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(cid, forHTTPHeaderField: "simkl-api-key")
        req.setValue("PirateFlix/\(appVersion)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        _ = try? await urlSession.data(for: req)
    }

    // MARK: - Helpers IDs (IMDb, TMDB, Kitsu, MAL, AniList)

    private func extractPreferredContentId(from ids: [String: Any]?) -> String? {
        guard let ids else { return nil }
        if let imdb = ids["imdb"] as? String, imdb.hasPrefix("tt") {
            return imdb
        }
        if let tmdbInt = ids["tmdb"] as? Int, tmdbInt > 0 {
            return "tmdb:\(tmdbInt)"
        }
        if let tmdbStr = ids["tmdb"] as? String, !tmdbStr.isEmpty {
            return "tmdb:\(tmdbStr)"
        }
        if let kitsu = ids["kitsu"] as? Int, kitsu > 0 {
            return "kitsu:\(kitsu)"
        }
        if let mal = ids["mal"] as? Int, mal > 0 {
            return "mal:\(mal)"
        }
        return nil
    }

    private func buildTrackerIds(from rawId: String) -> [String: Any] {
        let clean = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix("tt") {
            let base = clean.split(separator: ":").first.map(String.init) ?? clean
            return ["imdb": base]
        }
        if clean.lowercased().hasPrefix("tmdb:") {
            let numStr = clean.dropFirst(5).split(separator: ":").first.map(String.init) ?? ""
            if let num = Int(numStr) { return ["tmdb": num] }
        }
        if clean.lowercased().hasPrefix("kitsu:") {
            let numStr = clean.dropFirst(6).split(separator: ":").first.map(String.init) ?? ""
            if let num = Int(numStr) { return ["kitsu": num] }
        }
        if clean.lowercased().hasPrefix("mal:") {
            let numStr = clean.dropFirst(4).split(separator: ":").first.map(String.init) ?? ""
            if let num = Int(numStr) { return ["mal": num] }
        }
        if clean.lowercased().hasPrefix("anilist:") {
            let numStr = clean.dropFirst(8).split(separator: ":").first.map(String.init) ?? ""
            if let num = Int(numStr) { return ["anilist": num] }
        }
        return [:]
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
