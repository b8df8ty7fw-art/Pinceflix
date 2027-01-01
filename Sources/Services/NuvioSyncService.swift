import Foundation
import CoreImage
import UIKit

struct NuvioQRLoginSession: Equatable {
    let anonAccessToken: String
    let deviceNonce: String
    let deviceCode: String
    let userCode: String
    let verificationURI: String
    let verificationURIComplete: String
    let pollIntervalSeconds: Int
}

enum NuvioQRCodeGenerator {
    static func image(for text: String) -> UIImage? {
        guard let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let ctx = CIContext()
        guard let cg = ctx.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

struct NuvioSession: Codable, Equatable {
    let email: String
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
}

struct NuvioRemoteProfile: Decodable {
    let profileIndex: Int
    let name: String
    let avatarColorHex: String?
    let usesPrimaryAddons: Bool
    let avatarUrl: String?

    enum CodingKeys: String, CodingKey {
        case profileIndex = "profile_index"
        case name
        case avatarColorHex = "avatar_color_hex"
        case usesPrimaryAddons = "uses_primary_addons"
        case avatarUrl = "avatar_url"
    }

    init(profileIndex: Int, name: String, avatarColorHex: String? = nil, usesPrimaryAddons: Bool = false, avatarUrl: String? = nil) {
        self.profileIndex = profileIndex
        self.name = name
        self.avatarColorHex = avatarColorHex
        self.usesPrimaryAddons = usesPrimaryAddons
        self.avatarUrl = avatarUrl
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profileIndex = try c.decode(Int.self, forKey: .profileIndex)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        avatarColorHex = try? c.decodeIfPresent(String.self, forKey: .avatarColorHex)
        usesPrimaryAddons = (try? c.decode(Bool.self, forKey: .usesPrimaryAddons)) ?? false
        let rawUrl = (try? c.decodeIfPresent(String.self, forKey: .avatarUrl))?.trimmingCharacters(in: .whitespacesAndNewlines)
        avatarUrl = (rawUrl?.hasPrefix("http") == true) ? rawUrl : nil
    }
}

struct NuvioAddonRow: Decodable {
    let url: String
    let enabled: Bool
    let sortOrder: Int

    enum CodingKeys: String, CodingKey {
        case url
        case enabled
        case sortOrder = "sort_order"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = (try? c.decode(String.self, forKey: .url)) ?? ""
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? true
        sortOrder = (try? c.decode(Int.self, forKey: .sortOrder)) ?? 0
    }
}

struct NuvioWatchProgressRecord: Codable {
    let contentId: String
    let contentType: String
    let videoId: String
    let season: Int?
    let episode: Int?
    let position: Int64
    let duration: Int64
    let lastWatched: Int64
    let progressKey: String

    enum CodingKeys: String, CodingKey {
        case contentId = "content_id"
        case contentType = "content_type"
        case videoId = "video_id"
        case season
        case episode
        case position
        case duration
        case lastWatched = "last_watched"
        case progressKey = "progress_key"
    }

    init(
        contentId: String,
        contentType: String,
        videoId: String,
        season: Int?,
        episode: Int?,
        position: Int64,
        duration: Int64,
        lastWatched: Int64,
        progressKey: String
    ) {
        self.contentId = contentId
        self.contentType = contentType
        self.videoId = videoId
        self.season = season
        self.episode = episode
        self.position = position
        self.duration = duration
        self.lastWatched = lastWatched
        self.progressKey = progressKey
    }

    /// Décodage défensif : tolère les nombres flottants, chaînes numériques ou clés nulles/absentes venant de Web/Android/Nuvio
    /// (évite que `try? pullWatchProgress()` échoue silencieusement sur Apple TV dès qu'une seule ligne a un champ null/Double !).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func decodeInt64Lossy(_ key: CodingKeys) -> Int64 {
            if let v = try? c.decode(Int64.self, forKey: key) { return v }
            if let d = try? c.decode(Double.self, forKey: key) { return Int64(d.rounded()) }
            if let s = try? c.decode(String.self, forKey: key) {
                if let i = Int64(s) { return i }
                if let d = Double(s) { return Int64(d.rounded()) }
            }
            return 0
        }
        func decodeIntOptLossy(_ key: CodingKeys) -> Int? {
            if let v = try? c.decodeIfPresent(Int.self, forKey: key) { return v }
            if let d = try? c.decodeIfPresent(Double.self, forKey: key) { return Int(d.rounded()) }
            if let s = try? c.decodeIfPresent(String.self, forKey: key), let i = Int(s) { return i }
            return nil
        }
        let cid = (try? c.decode(String.self, forKey: .contentId))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        contentId = cid
        contentType = (try? c.decode(String.self, forKey: .contentType))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "movie"
        videoId = (try? c.decodeIfPresent(String.self, forKey: .videoId))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? cid
        season = decodeIntOptLossy(.season)
        episode = decodeIntOptLossy(.episode)
        position = decodeInt64Lossy(.position)
        duration = decodeInt64Lossy(.duration)
        lastWatched = decodeInt64Lossy(.lastWatched)
        progressKey = (try? c.decodeIfPresent(String.self, forKey: .progressKey)) ?? cid
    }
}

struct NuvioLibraryItemRecord: Codable {
    let contentId: String
    let contentType: String
    let name: String
    let poster: String?
    let posterShape: String?
    let background: String?
    let description: String?
    let releaseInfo: String?
    let imdbRating: Double?
    let genres: [String]?
    let addonBaseUrl: String?
    let addedAt: Int64?

    enum CodingKeys: String, CodingKey {
        case contentId = "content_id"
        case contentType = "content_type"
        case name
        case poster
        case posterShape = "poster_shape"
        case background
        case description
        case releaseInfo = "release_info"
        case imdbRating = "imdb_rating"
        case genres
        case addonBaseUrl = "addon_base_url"
        case addedAt = "added_at"
    }

    init(
        contentId: String,
        contentType: String,
        name: String,
        poster: String?,
        posterShape: String?,
        background: String?,
        description: String?,
        releaseInfo: String?,
        imdbRating: Double?,
        genres: [String]?,
        addonBaseUrl: String?,
        addedAt: Int64?
    ) {
        self.contentId = contentId
        self.contentType = contentType
        self.name = name
        self.poster = poster
        self.posterShape = posterShape
        self.background = background
        self.description = description
        self.releaseInfo = releaseInfo
        self.imdbRating = imdbRating
        self.genres = genres
        self.addonBaseUrl = addonBaseUrl
        self.addedAt = addedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        contentId = (try? c.decode(String.self, forKey: .contentId)) ?? ""
        contentType = (try? c.decode(String.self, forKey: .contentType)) ?? "movie"
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? contentId
        poster = try? c.decodeIfPresent(String.self, forKey: .poster)
        posterShape = try? c.decodeIfPresent(String.self, forKey: .posterShape)
        background = try? c.decodeIfPresent(String.self, forKey: .background)
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        releaseInfo = try? c.decodeIfPresent(String.self, forKey: .releaseInfo)
        if let d = try? c.decodeIfPresent(Double.self, forKey: .imdbRating) {
            imdbRating = d
        } else if let s = try? c.decodeIfPresent(String.self, forKey: .imdbRating), let d = Double(s) {
            imdbRating = d
        } else {
            imdbRating = nil
        }
        genres = try? c.decodeIfPresent([String].self, forKey: .genres)
        addonBaseUrl = try? c.decodeIfPresent(String.self, forKey: .addonBaseUrl)
        if let a = try? c.decodeIfPresent(Int64.self, forKey: .addedAt) {
            addedAt = a
        } else if let d = try? c.decodeIfPresent(Double.self, forKey: .addedAt) {
            addedAt = Int64(d.rounded())
        } else {
            addedAt = nil
        }
    }
}

private struct LossyDecodableItem<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) {
        self.value = try? T(from: decoder)
    }
}

private struct SupabaseAuthResponse: Decodable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int?
    let user: SupabaseUser?

    struct SupabaseUser: Decodable {
        let email: String?
    }

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case user
    }
}

private struct SupabaseErrorResponse: Decodable {
    let errorDescription: String?
    let msg: String?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case errorDescription = "error_description"
        case msg
        case message
    }
}

enum NuvioSyncError: LocalizedError {
    case notAuthenticated
    case authFailed(String)
    case networkFailed(String)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated: return "Compte Nuvio non connecté."
        case .authFailed(let m): return m
        case .networkFailed(let m): return m
        }
    }
}

/// Synchronisation officielle avec le backend Supabase Nuvio (`https://api.nuvio.tv`) :
/// - Profils + Addons AIOStreams
/// - Historique « Reprendre la lecture » (bidirectionnel)
/// - Bibliothèque « Ma liste » (bidirectionnel)
final class NuvioSyncService {
    static let shared = NuvioSyncService()

    private let baseURL = "https://api.nuvio.tv"
    private let apiKey = "sb_publishable_1Clq8rlTVACkdcZuqr6_AD__xUUC_EN"
    private let sessionKey = "pinceflix_nuvio_session_v1"

    private let urlSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 18
        cfg.timeoutIntervalForResource = 30
        return URLSession(configuration: cfg)
    }()

    private init() {}

    func loadSavedSession() -> NuvioSession? {
        guard let data = UserDefaults.standard.data(forKey: sessionKey) else { return nil }
        return try? JSONDecoder().decode(NuvioSession.self, from: data)
    }

    func saveSession(_ session: NuvioSession?) {
        if let session, let data = try? JSONEncoder().encode(session) {
            UserDefaults.standard.set(data, forKey: sessionKey)
        } else {
            UserDefaults.standard.removeObject(forKey: sessionKey)
        }
    }

    func signIn(email: String, password: String) async throws -> NuvioSession {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanEmail.isEmpty, !password.isEmpty else {
            throw NuvioSyncError.authFailed("E-mail et mot de passe requis.")
        }
        guard let url = URL(string: "\(baseURL)/auth/v1/token?grant_type=password") else {
            throw NuvioSyncError.networkFailed("URL invalide")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "email": cleanEmail,
            "password": password
        ])

        let (data, resp) = try await urlSession.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            let errObj = try? JSONDecoder().decode(SupabaseErrorResponse.self, from: data)
            let msg = errObj?.errorDescription ?? errObj?.msg ?? errObj?.message ?? "Identifiants Nuvio invalides (HTTP \(status))."
            throw NuvioSyncError.authFailed(msg)
        }

        let auth = try JSONDecoder().decode(SupabaseAuthResponse.self, from: data)
        let ttl = TimeInterval(max(60, (auth.expiresIn ?? 3600) - 60))
        let session = NuvioSession(
            email: auth.user?.email ?? cleanEmail,
            accessToken: auth.accessToken,
            refreshToken: auth.refreshToken,
            expiresAt: Date().addingTimeInterval(ttl)
        )
        saveSession(session)
        return session
    }

    func signOut() {
        saveSession(nil)
    }

    // MARK: - Connexion par QR Code & Code court officiel Nuvio (https://nuvio.tv/link)
    private struct DeviceLoginStartRow: Decodable {
        let deviceCode: String
        let userCode: String
        let verificationURI: String
        let verificationURIComplete: String
        let pollIntervalSeconds: Int?

        enum CodingKeys: String, CodingKey {
            case deviceCode = "device_code"
            case userCode = "user_code"
            case verificationURI = "verification_uri"
            case verificationURIComplete = "verification_uri_complete"
            case pollIntervalSeconds = "poll_interval_seconds"
        }
    }

    private struct TvLoginPollRow: Decodable {
        let status: String
        let pollIntervalSeconds: Int?

        enum CodingKeys: String, CodingKey {
            case status
            case pollIntervalSeconds = "poll_interval_seconds"
        }
    }

    private struct TvLoginExchangeResponse: Decodable {
        let accessToken: String
        let refreshToken: String
        let expiresIn: Double?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case expiresIn = "expires_in"
        }
    }

    private struct SupabaseUserResponse: Decodable {
        let email: String?
    }

    func startQRLogin(deviceName: String) async throws -> NuvioQRLoginSession {
        // 1) Session anonyme temporaire Supabase
        guard let signUpURL = URL(string: "\(baseURL)/auth/v1/signup") else {
            throw NuvioSyncError.networkFailed("URL invalide")
        }
        var sReq = URLRequest(url: signUpURL)
        sReq.httpMethod = "POST"
        sReq.setValue(apiKey, forHTTPHeaderField: "apikey")
        sReq.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        sReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        sReq.httpBody = try JSONSerialization.data(withJSONObject: ["data": [String: String]()])

        let (sData, sResp) = try await urlSession.data(for: sReq)
        let sStatus = (sResp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(sStatus) else {
            throw NuvioSyncError.authFailed("Impossible d'initialiser le QR code Nuvio (HTTP \(sStatus)).")
        }
        let anonAuth = try JSONDecoder().decode(SupabaseAuthResponse.self, from: sData)
        let anonToken = anonAuth.accessToken
        let nonce = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()

        // 2) Démarrer la session device_login (code court + QR code https://nuvio.tv/link?code=...)
        guard let rpcURL = URL(string: "\(baseURL)/rest/v1/rpc/start_device_login_session") else {
            throw NuvioSyncError.networkFailed("URL RPC invalide")
        }
        var rReq = URLRequest(url: rpcURL)
        rReq.httpMethod = "POST"
        rReq.setValue(apiKey, forHTTPHeaderField: "apikey")
        rReq.setValue("Bearer \(anonToken)", forHTTPHeaderField: "Authorization")
        rReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        rReq.httpBody = try JSONSerialization.data(withJSONObject: [
            "p_device_nonce": nonce,
            "p_redirect_base_url": "https://nuvio.tv/link",
            "p_device_type": "tv",
            "p_device_name": deviceName
        ])

        let (rData, rResp) = try await urlSession.data(for: rReq)
        let rStatus = (rResp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(rStatus),
              let rows = try? JSONDecoder().decode([DeviceLoginStartRow].self, from: rData),
              let first = rows.first else {
            throw NuvioSyncError.networkFailed("Erreur génération QR code Nuvio (HTTP \(rStatus)).")
        }

        return NuvioQRLoginSession(
            anonAccessToken: anonToken,
            deviceNonce: nonce,
            deviceCode: first.deviceCode,
            userCode: first.userCode,
            verificationURI: first.verificationURI,
            verificationURIComplete: first.verificationURIComplete,
            pollIntervalSeconds: max(2, first.pollIntervalSeconds ?? 3)
        )
    }

    func pollQRLogin(qr: NuvioQRLoginSession) async throws -> String {
        guard let url = URL(string: "\(baseURL)/rest/v1/rpc/poll_tv_login_session") else {
            throw NuvioSyncError.networkFailed("URL poll invalide")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(qr.anonAccessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "p_code": qr.deviceCode,
            "p_device_nonce": qr.deviceNonce
        ])

        let (data, resp) = try await urlSession.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status),
              let rows = try? JSONDecoder().decode([TvLoginPollRow].self, from: data),
              let first = rows.first else {
            return "pending"
        }
        return first.status.lowercased()
    }

    func exchangeQRLogin(qr: NuvioQRLoginSession) async throws -> NuvioSession {
        guard let url = URL(string: "\(baseURL)/functions/v1/tv-logins-exchange") else {
            throw NuvioSyncError.networkFailed("URL exchange invalide")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(qr.anonAccessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "code": qr.deviceCode,
            "device_nonce": qr.deviceNonce
        ])

        let (data, resp) = try await urlSession.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            throw NuvioSyncError.authFailed("Échec validation du QR code (HTTP \(status)).")
        }
        let ex = try JSONDecoder().decode(TvLoginExchangeResponse.self, from: data)

        // Résoudre l'e-mail utilisateur avec le nouveau token
        var email = "Compte Nuvio"
        if let userURL = URL(string: "\(baseURL)/auth/v1/user") {
            var uReq = URLRequest(url: userURL)
            uReq.httpMethod = "GET"
            uReq.setValue(apiKey, forHTTPHeaderField: "apikey")
            uReq.setValue("Bearer \(ex.accessToken)", forHTTPHeaderField: "Authorization")
            if let (uData, uResp) = try? await urlSession.data(for: uReq),
               let uHttp = uResp as? HTTPURLResponse, (200...299).contains(uHttp.statusCode),
               let uObj = try? JSONDecoder().decode(SupabaseUserResponse.self, from: uData),
               let mail = uObj.email, !mail.isEmpty {
                email = mail
            }
        }

        let ttl = TimeInterval(max(60, Int((ex.expiresIn ?? 3600) - 60)))
        let session = NuvioSession(
            email: email,
            accessToken: ex.accessToken,
            refreshToken: ex.refreshToken,
            expiresAt: Date().addingTimeInterval(ttl)
        )
        saveSession(session)
        return session
    }

    private func validAccessToken() async throws -> String {
        guard var sess = loadSavedSession() else {
            throw NuvioSyncError.notAuthenticated
        }
        if sess.expiresAt > Date().addingTimeInterval(30) {
            return sess.accessToken
        }
        guard let url = URL(string: "\(baseURL)/auth/v1/token?grant_type=refresh_token") else {
            throw NuvioSyncError.networkFailed("URL invalide")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "refresh_token": sess.refreshToken
        ])

        let (data, resp) = try await urlSession.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            saveSession(nil)
            throw NuvioSyncError.notAuthenticated
        }
        let refreshed = try JSONDecoder().decode(SupabaseAuthResponse.self, from: data)
        let ttl = TimeInterval(max(60, (refreshed.expiresIn ?? 3600) - 60))
        sess.accessToken = refreshed.accessToken
        sess.refreshToken = refreshed.refreshToken
        sess.expiresAt = Date().addingTimeInterval(ttl)
        saveSession(sess)
        return sess.accessToken
    }

    private func callRPC<T: Decodable>(_ name: String, params: [String: Any] = [:]) async throws -> T {
        let token = try await validAccessToken()
        guard let url = URL(string: "\(baseURL)/rest/v1/rpc/\(name)") else {
            throw NuvioSyncError.networkFailed("URL RPC invalide")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: params)

        let (data, resp) = try await urlSession.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            throw NuvioSyncError.networkFailed("Erreur RPC \(name) (HTTP \(status))")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func callRPCVoid(_ name: String, bodyData: Data) async throws {
        let token = try await validAccessToken()
        guard let url = URL(string: "\(baseURL)/rest/v1/rpc/\(name)") else {
            throw NuvioSyncError.networkFailed("URL RPC invalide")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = bodyData

        let (_, resp) = try await urlSession.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            throw NuvioSyncError.networkFailed("Erreur push RPC \(name) (HTTP \(status))")
        }
    }

    private func fetchAddonRows(query: String, token: String) async -> [NuvioAddonRow] {
        guard let url = URL(string: "\(baseURL)/rest/v1/\(query)") else { return [] }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        guard let (data, resp) = try? await urlSession.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode,
              (200...299).contains(status),
              let rows = try? JSONDecoder().decode([NuvioAddonRow].self, from: data) else {
            return []
        }
        return rows.filter { !$0.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private func pickBestManifestURL(from rows: [NuvioAddonRow]) -> String? {
        let enabledURLs = rows.filter(\.enabled).map { ensureManifestURL($0.url) }
        let allURLs = rows.map { ensureManifestURL($0.url) }
        return enabledURLs.first(where: { $0.lowercased().contains("aiostreams") })
            ?? enabledURLs.first(where: { !$0.lowercased().contains("cinemeta") })
            ?? enabledURLs.first
            ?? allURLs.first(where: { $0.lowercased().contains("aiostreams") })
            ?? allURLs.first(where: { !$0.lowercased().contains("cinemeta") })
            ?? allURLs.first
    }

    func fetchAddons(forProfileIndex profileIndex: Int) async throws -> [NuvioAddonRow] {
        let token = try await validAccessToken()
        var rows = await fetchAddonRows(
            query: "addons?select=*&profile_id=eq.\(profileIndex)&order=sort_order.asc",
            token: token
        )
        // Repli pour les anciens comptes dont les addons du profil principal (#1) ont profile_id NULL
        if rows.isEmpty && profileIndex == 1 {
            rows = await fetchAddonRows(
                query: "addons?select=*&profile_id=is.null&order=sort_order.asc",
                token: token
            )
        }
        return rows
    }

    func pullProfilesWithAddons() async throws -> [(profile: NuvioRemoteProfile, manifestURL: String, extraManifestURLs: [String])] {
        let token = try await validAccessToken()
        var remoteProfiles: [NuvioRemoteProfile] = try await callRPC("sync_pull_profiles")
        remoteProfiles.sort { $0.profileIndex < $1.profileIndex }

        var addonsByIdx: [Int: [NuvioAddonRow]] = [:]
        let primaryRows = (try? await fetchAddons(forProfileIndex: 1)) ?? []
        addonsByIdx[1] = primaryRows

        // Si le serveur Nuvio omet la ligne du profil #1 mais possède des addons pour #1, le recréer en tête
        if !remoteProfiles.contains(where: { $0.profileIndex == 1 }) && !primaryRows.isEmpty {
            remoteProfiles.insert(
                NuvioRemoteProfile(profileIndex: 1, name: "Profil principal", avatarColorHex: "#B91C1C", usesPrimaryAddons: false),
                at: 0
            )
        }

        // Repli global si un profil n'a pas encore d'addon attaché à son profile_id
        var fallbackAllRows: [NuvioAddonRow]? = nil
        var result: [(NuvioRemoteProfile, String, [String])] = []

        for rp in remoteProfiles {
            let effIdx = (rp.usesPrimaryAddons && rp.profileIndex != 1) ? 1 : rp.profileIndex
            let rows: [NuvioAddonRow]
            if let cached = addonsByIdx[effIdx] {
                rows = cached
            } else {
                let fetched = (try? await fetchAddons(forProfileIndex: effIdx)) ?? []
                addonsByIdx[effIdx] = fetched
                rows = fetched
            }

            let extraURLs = Array(NSOrderedSet(array: rows.filter(\.enabled).map { ensureManifestURL($0.url) }).compactMap { $0 as? String })
            var chosen = pickBestManifestURL(from: rows)
            if chosen == nil && effIdx != 1 {
                chosen = pickBestManifestURL(from: primaryRows)
            }
            if chosen == nil {
                if fallbackAllRows == nil {
                    fallbackAllRows = await fetchAddonRows(
                        query: "addons?select=*&order=profile_id.asc,sort_order.asc",
                        token: token
                    )
                }
                chosen = pickBestManifestURL(from: fallbackAllRows ?? [])
            }

            if let chosen, !chosen.isEmpty {
                result.append((rp, chosen, extraURLs))
            }
        }
        return result
    }

    /// Récupère la clé API TMDB enregistrée dans le compte Nuvio (si configurée) via `sync_pull_provider_credentials`.
    func pullTMDBApiKey(profileIndex: Int) async -> String? {
        guard let token = try? await validAccessToken(),
              let url = URL(string: "\(baseURL)/rest/v1/rpc/sync_pull_provider_credentials") else {
            return nil
        }
        let candidates = [profileIndex]
        for pid in candidates {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue(apiKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["p_profile_id": pid])
            guard let (data, resp) = try? await urlSession.data(for: req),
                  let status = (resp as? HTTPURLResponse)?.statusCode,
                  (200...299).contains(status),
                  let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
                continue
            }
            for row in rows {
                let provider = (row["provider"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard provider == "tmdb" else { continue }
                if let cred = row["credential_json"] as? [String: Any] {
                    let key = (cred["api_key"] as? String ?? cred["apiKey"] as? String ?? cred["key"] as? String ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !key.isEmpty { return key }
                } else if let rawStr = row["credential_json"] as? String,
                          let strData = rawStr.data(using: .utf8),
                          let cred = (try? JSONSerialization.jsonObject(with: strData)) as? [String: Any] {
                    let key = (cred["api_key"] as? String ?? cred["apiKey"] as? String ?? cred["key"] as? String ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !key.isEmpty { return key }
                }
            }
        }
        return nil
    }

    /// Récupère automatiquement les identifiants OAuth Trakt & Simkl enregistrés dans le compte Nuvio (si configurés).
    func pullTrackerCredentials(profileIndex: Int) async -> (traktClientId: String?, traktClientSecret: String?, simklClientId: String?) {
        guard let token = try? await validAccessToken(),
              let url = URL(string: "\(baseURL)/rest/v1/rpc/sync_pull_provider_credentials") else {
            return (nil, nil, nil)
        }
        var traktId: String? = nil
        var traktSecret: String? = nil
        var simklId: String? = nil
        let candidates = [profileIndex]
        for pid in candidates {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue(apiKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["p_profile_id": pid])
            guard let (data, resp) = try? await urlSession.data(for: req),
                  let status = (resp as? HTTPURLResponse)?.statusCode,
                  (200...299).contains(status),
                  let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
                continue
            }
            for row in rows {
                let provider = (row["provider"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let cred: [String: Any]?
                if let dict = row["credential_json"] as? [String: Any] {
                    cred = dict
                } else if let rawStr = row["credential_json"] as? String,
                          let strData = rawStr.data(using: .utf8),
                          let dict = (try? JSONSerialization.jsonObject(with: strData)) as? [String: Any] {
                    cred = dict
                } else {
                    cred = nil
                }
                guard let cred else { continue }
                if provider == "trakt" {
                    let cid = (cred["client_id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let csec = (cred["client_secret"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if traktId == nil, !cid.isEmpty { traktId = cid }
                    if traktSecret == nil, !csec.isEmpty { traktSecret = csec }
                } else if provider == "simkl" {
                    let cid = (cred["client_id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if simklId == nil, !cid.isEmpty { simklId = cid }
                }
            }
            if traktId != nil && traktSecret != nil && simklId != nil { break }
        }
        return (traktId, traktSecret, simklId)
    }

    /// Sauvegarde les clés OAuth Trakt / Simkl dans Nuvio afin qu'elles soient disponibles automatiquement sur Apple TV / iPhone / iPad / Web.
    func pushTrackerCredentials(
        profileIndex: Int,
        traktClientId: String?,
        traktClientSecret: String?,
        simklClientId: String?
    ) async {
        guard let token = try? await validAccessToken(),
              let url = URL(string: "\(baseURL)/rest/v1/rpc/sync_push_provider_credentials") else {
            return
        }
        var rows: [[String: Any]] = []
        if let cid = traktClientId?.trimmingCharacters(in: .whitespacesAndNewlines), !cid.isEmpty,
           let csec = traktClientSecret?.trimmingCharacters(in: .whitespacesAndNewlines), !csec.isEmpty {
            rows.append([
                "provider": "trakt",
                "credential_json": [
                    "client_id": cid,
                    "client_secret": csec
                ]
            ])
        }
        if let sid = simklClientId?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty {
            rows.append([
                "provider": "simkl",
                "credential_json": [
                    "client_id": sid
                ]
            ])
        }
        guard !rows.isEmpty else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "p_profile_id": profileIndex,
            "p_rows": rows
        ])
        _ = try? await urlSession.data(for: req)
    }

    func pullWatchProgress(profileIndex: Int) async throws -> [NuvioWatchProgressRecord] {
        let raw: [LossyDecodableItem<NuvioWatchProgressRecord>] = try await callRPC("sync_pull_watch_progress", params: [
            "p_profile_id": profileIndex
        ])
        return raw.compactMap(\.value).filter { !$0.contentId.isEmpty }
    }

    func pushWatchProgress(profileIndex: Int, progress: WatchProgress) async throws {
        try await pushWatchProgressBatch(profileIndex: profileIndex, progresses: [progress])
    }

    func pushWatchProgressBatch(profileIndex: Int, progresses: [WatchProgress]) async throws {
        guard !progresses.isEmpty else { return }
        let records: [NuvioWatchProgressRecord] = progresses.map { progress in
            let parsed = parseSeasonEpisode(from: progress.episodeId)
            let key: String
            if let s = parsed.season, let e = parsed.episode {
                key = "\(progress.item.id)_s\(s)e\(e)"
            } else {
                key = progress.item.id
            }
            return NuvioWatchProgressRecord(
                contentId: progress.item.id,
                contentType: progress.item.type,
                videoId: progress.episodeId ?? progress.item.id,
                season: parsed.season,
                episode: parsed.episode,
                position: Int64((progress.positionSeconds * 1000.0).rounded()),
                duration: Int64((progress.durationSeconds * 1000.0).rounded()),
                lastWatched: Int64((progress.updatedAt.timeIntervalSince1970 * 1000.0).rounded()),
                progressKey: key
            )
        }
        struct PushPayload: Encodable {
            let p_profile_id: Int
            let p_entries: [NuvioWatchProgressRecord]
        }
        let body = try JSONEncoder().encode(PushPayload(p_profile_id: profileIndex, p_entries: records))
        try await callRPCVoid("sync_push_watch_progress", bodyData: body)
    }

    func pullLibrary(profileIndex: Int) async throws -> [NuvioLibraryItemRecord] {
        let raw: [LossyDecodableItem<NuvioLibraryItemRecord>] = try await callRPC("sync_pull_library", params: [
            "p_profile_id": profileIndex,
            "p_limit": 200,
            "p_offset": 0
        ])
        return raw.compactMap(\.value).filter { !$0.contentId.isEmpty }
    }

    func pushLibrary(profileIndex: Int, items: [MetaPreview]) async throws {
        guard !items.isEmpty else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        let mapped = items.map { item in
            NuvioLibraryItemRecord(
                contentId: item.id,
                contentType: item.type,
                name: item.name,
                poster: item.poster,
                posterShape: "POSTER",
                background: item.background,
                description: item.description,
                releaseInfo: item.releaseInfo,
                imdbRating: item.imdbRating.flatMap(Double.init),
                genres: item.genres ?? [],
                addonBaseUrl: nil,
                addedAt: nowMs
            )
        }
        struct PushLibPayload: Encodable {
            let p_profile_id: Int
            let p_items: [NuvioLibraryItemRecord]
        }
        let body = try JSONEncoder().encode(PushLibPayload(p_profile_id: profileIndex, p_items: mapped))
        try await callRPCVoid("sync_push_library", bodyData: body)
    }

    private func ensureManifestURL(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasSuffix("/manifest.json") { return t }
        return t.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/manifest.json"
    }

    private func parseSeasonEpisode(from episodeId: String?) -> (season: Int?, episode: Int?) {
        guard let episodeId else { return (nil, nil) }
        let parts = episodeId.split(separator: ":")
        if parts.count >= 3, let s = Int(parts[parts.count - 2]), let e = Int(parts[parts.count - 1]) {
            return (s, e)
        }
        return (nil, nil)
    }

    // MARK: - Synchronisation Cloud de la configuration complète par profil (Mode TV + réglages + clé TMDB + avatar + favoris TV)

    private func originClientId() -> String {
        let key = "pinceflix_apple_origin_client_id"
        if let existing = UserDefaults.standard.string(forKey: key), !existing.isEmpty {
            return existing
        }
        #if os(tvOS)
        let prefix = "pinceflix-tvos"
        #elseif os(macOS)
        let prefix = "pinceflix-macos"
        #else
        let prefix = "pinceflix-ios"
        #endif
        let created = "\(prefix)-\(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased())"
        UserDefaults.standard.set(created, forKey: key)
        return created
    }

    private func parseSettingsJsonField(_ obj: [String: Any]) -> [String: Any] {
        if let dict = obj["settings_json"] as? [String: Any] {
            return dict
        }
        if let str = obj["settings_json"] as? String,
           let d = str.data(using: .utf8),
           let parsed = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            return parsed
        }
        return obj
    }

    func pullRawSettingsBlob(profileIndex: Int) async -> [String: Any]? {
        guard let token = try? await validAccessToken(),
              let url = URL(string: "\(baseURL)/rest/v1/rpc/sync_pull_profile_settings_blob") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "p_profile_id": profileIndex,
            "p_platform": "tv"
        ])
        guard let (data, resp) = try? await urlSession.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode,
              (200...299).contains(status),
              let raw = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        if let arr = raw as? [[String: Any]], let first = arr.first {
            return parseSettingsJsonField(first)
        }
        if let dict = raw as? [String: Any] {
            return parseSettingsJsonField(dict)
        }
        return nil
    }

    func pullPirateFlixProfileConfig(profileIndex: Int) async -> [String: Any]? {
        guard let root = await pullRawSettingsBlob(profileIndex: profileIndex) else { return nil }
        return root["pinceflix_v1"] as? [String: Any]
    }

    func pullRawHomeCatalogSettings(profileIndex: Int) async -> [String: Any]? {
        guard let token = try? await validAccessToken(),
              let url = URL(string: "\(baseURL)/rest/v1/rpc/sync_pull_home_catalog_settings") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "p_profile_id": profileIndex,
            "p_platform": "tv"
        ])
        guard let (data, resp) = try? await urlSession.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode,
              (200...299).contains(status),
              let raw = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        if let arr = raw as? [[String: Any]], let first = arr.first {
            return parseSettingsJsonField(first)
        }
        if let dict = raw as? [String: Any] {
            return parseSettingsJsonField(dict)
        }
        return nil
    }

    private func mergeLightFlags(baseCfg: [String: Any]?, flags: [String: Any]?) -> [String: Any]? {
        guard let flags else { return baseCfg }
        var out = baseCfg ?? [:]
        let fUp = (flags["updatedAtMs"] as? NSNumber)?.int64Value ?? 0
        let bUp = (out["updatedAtMs"] as? NSNumber)?.int64Value ?? 0
        let fTvTs = (flags["tvModeUpdatedAtMs"] as? NSNumber)?.int64Value ?? fUp
        let bTvTs = (out["tvModeUpdatedAtMs"] as? NSNumber)?.int64Value ?? bUp
        if let fTv = flags["isTvMode"] as? Bool, (out["isTvMode"] == nil || fTvTs >= bTvTs) {
            out["isTvMode"] = fTv
            if fTvTs > 0 { out["tvModeUpdatedAtMs"] = NSNumber(value: fTvTs) }
        }
        let fKidsTs = (flags["kidsModeUpdatedAtMs"] as? NSNumber)?.int64Value ?? fUp
        let bKidsTs = (out["kidsModeUpdatedAtMs"] as? NSNumber)?.int64Value ?? bUp
        if let fKids = flags["isKidsMode"] as? Bool, (out["isKidsMode"] == nil || fKidsTs >= bKidsTs) {
            out["isKidsMode"] = fKids
            if fKidsTs > 0 { out["kidsModeUpdatedAtMs"] = NSNumber(value: fKidsTs) }
        }
        if fUp > bUp {
            out["updatedAtMs"] = NSNumber(value: fUp)
        }
        return out
    }

    func pullAllPirateFlixProfileConfigs(profileIndices: [Int]) async -> [Int: [String: Any]] {
        var out: [Int: [String: Any]] = [:]
        if let token = try? await validAccessToken(),
           let url = URL(string: "\(baseURL)/rest/v1/profile_settings_blobs?select=profile_id,settings_json,updated_at&platform=eq.tv") {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue(apiKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if let (data, resp) = try? await urlSession.data(for: req),
               let status = (resp as? HTTPURLResponse)?.statusCode,
               (200...299).contains(status),
               let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] {
                for row in arr {
                    guard let pid = (row["profile_id"] as? NSNumber)?.intValue, pid > 0 else { continue }
                    let root = parseSettingsJsonField(row)
                    if let cfg = root["pinceflix_v1"] as? [String: Any] {
                        out[pid] = cfg
                    }
                }
            }
        }
        for pid in Set(profileIndices) where out[pid] == nil {
            if let cfg = await pullPirateFlixProfileConfig(profileIndex: pid) {
                out[pid] = cfg
            }
        }
        // 2e canal cloud léger (home_catalog_settings) : garantit 100 % la récupération de isTvMode / isKidsMode
        var flagsMap: [Int: [String: Any]] = [:]
        if let token = try? await validAccessToken(),
           let url = URL(string: "\(baseURL)/rest/v1/home_catalog_settings?select=profile_id,settings_json,updated_at&platform=eq.tv") {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue(apiKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if let (data, resp) = try? await urlSession.data(for: req),
               let status = (resp as? HTTPURLResponse)?.statusCode,
               (200...299).contains(status),
               let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] {
                for row in arr {
                    guard let pid = (row["profile_id"] as? NSNumber)?.intValue, pid > 0 else { continue }
                    let root = parseSettingsJsonField(row)
                    if let fl = root["pinceflix_flags_v1"] as? [String: Any] {
                        flagsMap[pid] = fl
                    }
                }
            }
        }
        for pid in Set(profileIndices) {
            if flagsMap[pid] == nil,
               let root = await pullRawHomeCatalogSettings(profileIndex: pid),
               let fl = root["pinceflix_flags_v1"] as? [String: Any] {
                flagsMap[pid] = fl
            }
            if let merged = mergeLightFlags(baseCfg: out[pid], flags: flagsMap[pid]) {
                out[pid] = merged
            }
        }
        return out
    }

    @discardableResult
    func pushPirateFlixProfileConfig(profileIndex: Int, config: [String: Any]) async -> Bool {
        var existingRoot = await pullRawSettingsBlob(profileIndex: profileIndex) ?? [:]
        existingRoot["pinceflix_v1"] = config
        let payload: [String: Any] = [
            "p_profile_id": profileIndex,
            "p_platform": "tv",
            "p_origin_client_id": originClientId(),
            "p_settings_json": existingRoot
        ]
        var ok = false
        if let body = try? JSONSerialization.data(withJSONObject: payload) {
            do {
                try await callRPCVoid("sync_push_profile_settings_blob", bodyData: body)
                ok = true
            } catch {
                ok = false
            }
        }
        // Fallback sans avatarImageBase64 si la payload complète est refusée pour taille
        if !ok, let b64 = config["avatarImageBase64"] as? String, !b64.isEmpty {
            var slimCfg = config
            slimCfg["avatarImageBase64"] = ""
            var slimRoot = existingRoot
            slimRoot["pinceflix_v1"] = slimCfg
            let slimPayload: [String: Any] = [
                "p_profile_id": profileIndex,
                "p_platform": "tv",
                "p_origin_client_id": originClientId(),
                "p_settings_json": slimRoot
            ]
            if let slimBody = try? JSONSerialization.data(withJSONObject: slimPayload) {
                do {
                    try await callRPCVoid("sync_push_profile_settings_blob", bodyData: slimBody)
                    ok = true
                } catch {}
            }
        }
        // Miroir ultra-léger (< 250 octets) dans home_catalog_settings pour synchroniser isTvMode / isKidsMode à 100 %
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        let upMs = (config["updatedAtMs"] as? NSNumber)?.int64Value ?? nowMs
        let lightFlags: [String: Any] = [
            "version": 1,
            "isTvMode": (config["isTvMode"] as? Bool) ?? false,
            "tvModeUpdatedAtMs": NSNumber(value: (config["tvModeUpdatedAtMs"] as? NSNumber)?.int64Value ?? upMs),
            "isKidsMode": (config["isKidsMode"] as? Bool) ?? false,
            "kidsModeUpdatedAtMs": NSNumber(value: (config["kidsModeUpdatedAtMs"] as? NSNumber)?.int64Value ?? upMs),
            "updatedAtMs": NSNumber(value: upMs)
        ]
        var hRoot = await pullRawHomeCatalogSettings(profileIndex: profileIndex) ?? [:]
        hRoot["pinceflix_flags_v1"] = lightFlags
        let hPayload: [String: Any] = [
            "p_profile_id": profileIndex,
            "p_platform": "tv",
            "p_origin_client_id": originClientId(),
            "p_settings_json": hRoot
        ]
        if let hBody = try? JSONSerialization.data(withJSONObject: hPayload) {
            do {
                try await callRPCVoid("sync_push_home_catalog_settings", bodyData: hBody)
                ok = true
            } catch {}
        }
        return ok
    }
}
