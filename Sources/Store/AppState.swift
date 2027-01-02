import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if os(tvOS)
import TVServices
#endif

enum ContentRating: String, Codable, Equatable {
    case liked = "liked"
    case disliked = "disliked"
}

struct RatedContentEntry: Codable, Equatable, Identifiable {
    var id: String { key }
    let key: String
    let itemId: String
    let type: String
    let name: String
    let genres: [String]
    let rating: ContentRating
    let updatedAt: Date
}

enum HeadphoneAudioMode: String, Codable, CaseIterable, Identifiable {
    case auto = "auto"
    case always = "always"
    case off = "off"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Auto (Casque / AirPods détecté — recommandé)"
        case .always: return "Toujours actif (Stéréo + voix claires)"
        case .off: return "Désactivé (Multicanal brut 5.1 / Home Cinéma)"
        }
    }
}

enum PlaybackLanguageMode: String, Codable, CaseIterable, Identifiable {
    case vf = "vf"
    case vostfr = "vostfr"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .vf: return "VF"
        case .vostfr: return "VOSTFR"
        }
    }

    var label: String {
        switch self {
        case .vf: return "VF (Français — sous-titres coupés)"
        case .vostfr: return "VOSTFR (Version Originale + sous-titres FR)"
        }
    }
}

struct DeepLinkTarget: Identifiable {
    let id = UUID()
    let preview: MetaPreview
    let episodeId: String?
    let autoPlay: Bool
}

enum PosterCardSize: String, CaseIterable, Identifiable {
    case compact
    case standard
    case large

    var id: String { rawValue }

    var label: String {
        switch self {
        case .compact: return "Réduit"
        case .standard: return "Standard (défaut)"
        case .large: return "Grand"
        }
    }

    var tvWidth: CGFloat {
        switch self {
        case .compact: return 156
        case .standard: return 184
        case .large: return 216
        }
    }

    var ipadWidth: CGFloat {
        switch self {
        case .compact: return 118
        case .standard: return 136
        case .large: return 160
        }
    }

    var iphoneWidth: CGFloat {
        switch self {
        case .compact: return 94
        case .standard: return 110
        case .large: return 130
        }
    }
}

struct CatalogSourceOption: Identifiable, Hashable {
    let id: String
    let label: String
    let subtitle: String
    let manifestURL: String
    let extraURLs: [String]
    let isTvSource: Bool
}

struct HomeRow: Identifiable {
    let id: String
    let title: String
    let type: String
    let items: [MetaPreview]
}

@MainActor
final class AppState: ObservableObject {
    @Published var profiles: [AddonProfile] = []
    @Published var activeProfileId: UUID?
    @Published var manifest: StremioManifest?
    @Published var homeHero: MetaPreview?
    @Published var heroSlides: [HeroSlide] = []
    @Published var homeRows: [HomeRow] = []
    @Published var isLoadingHome = false
    @Published var errorMessage: String?
    @Published var favorites: [MetaPreview] = []
    @Published var watchHistory: [WatchProgress] = []
    @Published var recentSearches: [String] = []
    @Published var searchQuery: String = ""
    @Published var searchResults: [MetaPreview] = []
    @Published var searchPeopleResults: [CastMember] = []
    @Published var searchFilter: String = "all"
    @Published var isSearchingCatalog: Bool = false
    @Published var contentRatings: [String: RatedContentEntry] = [:]
    @Published var recommendedForYou: [MetaPreview] = []
    @Published var recommendedMoviesForYou: [MetaPreview] = []
    @Published var recommendedSeriesForYou: [MetaPreview] = []
    @Published var becauseYouWatchedTitle: String? = nil
    @Published var becauseYouWatchedItems: [MetaPreview] = []
    @Published var top10FranceMovies: [MetaPreview] = []
    @Published var top10FranceSeries: [MetaPreview] = []
    var top10FranceDateIso: String = ""

    @Published var appTheme: String = "pirateflix" {
        didSet {
            AppBrandTheme.activeTheme = (appTheme == "pinceflix") ? "pinceflix" : "pirateflix"
        }
    }
    var isPirateFlixTheme: Bool { appTheme != "pinceflix" }
    var brandName: String { isPirateFlixTheme ? "PirateFlix" : "Pinceflix" }
    var brandUpper: String { isPirateFlixTheme ? "PIRATEFLIX" : "PINCEFLIX" }

    func pickNextPirateIntroIndex() -> Int {
        let key = "pirateflix_last_intro_idx_v1"
        let last = UserDefaults.standard.integer(forKey: key)
        let pool = [1, 2, 3].filter { $0 != last }
        let chosen = pool.randomElement() ?? 1
        UserDefaults.standard.set(chosen, forKey: key)
        return chosen
    }

    @Published var playIntroOnLaunch: Bool = true
    @Published var introSoundMode: IntroSoundMode = .custom
    @Published var autoPlayFirstStream: Bool = true
    @Published var autoPlayNextEpisode: Bool = false
    @Published var autoPlayShortEpisodes: Bool = true
    @Published var playbackLanguageMode: PlaybackLanguageMode = .vf
    @Published var autoReadSubtitles: Bool = true
    @Published var cinechatAutoVoice: Bool = true
    @Published var subtitleReadMode: SubtitleReadMode = .neural
    @Published var subtitleSpeechRate: Float = 0.54
    @Published var neuralTtsVoice: String = "fr-FR-HenriNeural"
    @Published var neuralTtsVolume: Float = 0.65
    @Published var neuralTtsRate: Float = 1.0
    @Published var subtitleFontScale: Double = 1.0
    @Published var subtitleTextOpacity: Double = 1.0
    @Published var subtitleBackgroundOpacity: Double = 0.0
    @Published var adaptToScreen: Bool = true
    @Published var hideIncompatibleQuality: Bool = true
    @Published var maxQualityPref: String = "auto"
    @Published var holdSpeedRate: Double = 2.0
    @Published var seekPreviewEnabled: Bool = true
    @Published var screensaverDelaySeconds: Int = 300
    @Published var showScreensaverNow: Bool = false
    @Published var posterCardSize: PosterCardSize = .standard
    @Published var isVideoPlayerActive: Bool = false

    // Détection automatique de mise à jour dès l'ouverture (affichée directement sur l'Accueil)
    @Published var availableUpdateVersion: String? = nil
    @Published var availableUpdateNotes: String = ""
    @Published var availableUpdateURL: URL? = nil
    @Published var updateDismissedForSession: Bool = false

    // Mode TV en direct type Freebox (strictement isolé par profil — zéro impact sur les profils Films/Séries)
    @Published var tvChannels: [TvChannelItem] = []
    @Published var tvCategories: [String] = []
    @Published var tvSportDisciplines: [String] = []
    @Published var tvSelectedCategory: String = "__all__"
    @Published var tvSelectedSportDiscipline: String = TvCatalogOrganizer.sportAll
    @Published var tvFavorites: [TvChannelItem] = []
    @Published var lastTvChannel: TvChannelItem? = nil
    @Published var tvEpgMap: [String: TvChannelEpg] = [:]
    @Published var isLoadingTvEpg: Bool = false
    @Published var tvSearchQuery: String = ""
    @Published var tvSearchRemoteResults: [TvChannelItem] = []
    @Published var tvRecentSearches: [String] = []
    @Published var isSearchingTv: Bool = false
    @Published var isLoadingTvHome: Bool = false
    @Published var tvStatusMessage: String = ""
    @Published var activeTvPlayback: PlaybackRequest? = nil
    @Published var tvModeVersion: Int = 0
    @Published var kidsModeVersion: Int = 0

    // Calendrier des sorties (épisodes séries suivies + sorties cinéma FR)
    @Published var calendarEntries: [CalendarEntry] = []
    @Published var isLoadingCalendar: Bool = false
    @Published var releaseNotificationsEnabled: Bool = false
    @Published var releaseAlertBanner: String? = nil
    private var calendarLoadedAt: Date = .distantPast
    private var calendarLoadedProfileId: UUID? = nil

    @Published var watchedEpisodeKeys: Set<String> = []
    var lastUserActivityUptime: TimeInterval = ProcessInfo.processInfo.systemUptime
    @Published var isAppInForeground: Bool = true
    #if canImport(UIKit)
    @Published var isVoiceOverActive: Bool = UIAccessibility.isVoiceOverRunning
    #else
    @Published var isVoiceOverActive: Bool = false
    #endif
    @Published var audioDelayMs: Int = 0
    @Published var headphoneAudioMode: HeadphoneAudioMode = .auto
    @Published var showProfilePicker: Bool = true
    @Published var showIntroNow: Bool = false
    @Published var pendingDeepLink: DeepLinkTarget?
    @Published var returnToHomeTrigger: Int = 0
    @Published var homeScrollToTopNonce: Int = 0
    var lastOpenedHomeRowId: String? = nil
    var lastOpenedHomeCardId: String? = nil
    var lastCollectionHomeRowId: String? = nil
    var lastCollectionHomeCardId: String? = nil
    @Published var restoreHomeCardNonce: Int = 0
    var isRestoringHomeCard: Bool = false

    // État persistant « Au hasard » (jamais réinitialisé au retour d'une fiche / lecteur : Films/Séries + Style + dernier tirage)
    @Published var randomFilterRaw: String = "movie"
    @Published var randomSelectedStyleKey: String = "all"
    @Published var randomPickedItem: MetaPreview? = nil
    @Published var randomPickedRuntime: Int = 0
    @Published var randomPickedAiPitch: String = ""
    var randomSeenIds: Set<String> = []
    var randomSeenTitles: Set<String> = []
    @Published var openedDetailFromRandom: Bool = false
    @Published var focusRandomRollNonce: Int = 0

    func rememberHomeCard(rowId: String, cardId: String) {
        lastOpenedHomeRowId = rowId
        lastOpenedHomeCardId = cardId
    }

    func rememberCollectionOrigin(homeRowId: String) {
        let rAnchor = "home_row_\(homeRowId)"
        let mCard = "more_\(homeRowId)"
        lastCollectionHomeRowId = rAnchor
        lastCollectionHomeCardId = mCard
        lastOpenedHomeRowId = rAnchor
        lastOpenedHomeCardId = mCard
    }

    func restoreCollectionOriginToHome() {
        if let rAnchor = lastCollectionHomeRowId, let mCard = lastCollectionHomeCardId {
            lastOpenedHomeRowId = rAnchor
            lastOpenedHomeCardId = mCard
            lastCollectionHomeRowId = nil
            lastCollectionHomeCardId = nil
            restoreHomeCardNonce &+= 1
        }
    }

    func clearRememberedHomeCard() {
        lastOpenedHomeRowId = nil
        lastOpenedHomeCardId = nil
        lastCollectionHomeRowId = nil
        lastCollectionHomeCardId = nil
    }
    @Published var nuvioEmail: String? = nil
    @Published var isSyncingNuvio: Bool = false
    @Published var nuvioSyncStatus: String = ""
    @Published var nuvioQRSession: NuvioQRLoginSession? = nil
    @Published var nuvioQRStatus: String = ""
    @Published var traktClientId: String = ""
    @Published var traktClientSecret: String = ""
    @Published var traktUsername: String? = nil
    @Published var traktQRSession: TrackerQRSession? = nil
    @Published var traktStatus: String = ""
    @Published var isSyncingTrakt: Bool = false
    @Published var simklClientId: String = ""
    @Published var simklUsername: String? = nil
    @Published var simklQRSession: TrackerQRSession? = nil
    @Published var simklStatus: String = ""
    @Published var isSyncingSimkl: Bool = false
    @Published var globalTmdbApiKey: String = ""
    @Published var isRepairingMetadata: Bool = false
    @Published var metadataRepairStatus: String = ""
    private var nuvioQRPollTask: Task<Void, Never>?
    private var traktQRPollTask: Task<Void, Never>?
    private var simklQRPollTask: Task<Void, Never>?
    private var refreshHomeGeneration: Int = 0

    private let profilesKey = "pinceflix_apple_profiles_v1"
    private let activeKey = "pinceflix_apple_active_profile_v1"
    private let favsKey = "pinceflix_apple_favorites_v1"
    private let historyKey = "pinceflix_apple_history_v1"
    private let ratingsKey = "pinceflix_content_ratings_v1"
    private let globalTmdbKey = "pinceflix_apple_global_tmdb_v1"
    private let traktClientIdKey = "pinceflix_trakt_client_id_v1"
    private let traktClientSecretKey = "pinceflix_trakt_client_secret_v1"
    private let simklClientIdKey = "pinceflix_simkl_client_id_v1"
    private let searchesKey = "pinceflix_apple_recent_searches_v1"
    private let introKey = "pinceflix_apple_play_intro_v1"
    private let introSoundKey = "pinceflix_apple_intro_sound_v1"
    private let autoPlayKey = "pinceflix_apple_auto_play_v1"
    private let autoPlayNextEpKey = "pinceflix_apple_auto_play_next_ep_v1"
    private let langModeKey = "pinceflix_apple_lang_mode_v1"
    private let preferFrAudioKey = "pinceflix_apple_prefer_fr_audio_v1"
    private let autoReadKey = "pinceflix_apple_auto_read_subs_v1"
    private let readModeKey = "pinceflix_apple_read_mode_v1"
    private let voMigratedV31Key = "pinceflix_apple_vo_migrated_v31"
    private let voMigratedV339Key = "pinceflix_apple_vo_migrated_v339"
    private let neuralTtsVoiceKey = "pinceflix_apple_neural_voice_v1"
    private let neuralTtsVolumeKey = "pinceflix_apple_neural_volume_v1"
    private let neuralTtsRateKey = "pinceflix_apple_neural_rate_v1"
    private let speechRateKey = "pinceflix_apple_speech_rate_v1"
    private let subScaleKey = "pinceflix_apple_sub_scale_v1"
    private let subBgOpacityKey = "pinceflix_sub_bg_opacity_v1"
    private let screensaverDelayKey = "pinceflix_screensaver_delay_v1"
    private let posterCardSizeKey = "pinceflix_poster_card_size_v1"
    private let watchedEpsKey = "pinceflix_watched_eps_v1"
    private let audioDelayKey = "pinceflix_apple_audio_delay_ms_v1"
    private let headphoneAudioModeKey = "pinceflix_apple_headphone_audio_mode_v1"
    private let titleLangPrefsKey = "pinceflix_title_lang_prefs_v1"
    private let titleAdPrefsKey = "pinceflix_title_ad_prefs_v1"
    private let tvModeMapKey = "pinceflix_tv_mode_profiles_v1"
    private let kidsModeMapKey = "pinceflix_kids_mode_profiles_v1"
    private let profileAvatarsMapKey = "pinceflix_profile_avatars_v1"
    private let profileAvatarUrlsMapKey = "pinceflix_profile_avatar_urls_v1"
    private let profileTmdbKeysMapKey = "pinceflix_profile_tmdb_keys_v1"
    private let tvFavsPrefix = "pinceflix_tv_favs_"
    private let tvLastPrefix = "pinceflix_tv_last_"

    var activeProfileIsTvMode: Bool {
        let _ = tvModeVersion
        return isProfileTvMode(activeProfile)
    }

    var activeProfileIsKidsMode: Bool {
        let _ = kidsModeVersion
        return isProfileKidsMode(activeProfile)
    }

    func isProfileKidsMode(_ profile: AddonProfile?) -> Bool {
        guard let profile else { return false }
        let dict = UserDefaults.standard.dictionary(forKey: kidsModeMapKey) as? [String: Bool] ?? [:]
        if let v = dict[profile.id.uuidString] { return v }
        if let idx = profile.nuvioProfileIndex, let v = dict["nuvio_\(idx)"] { return v }
        return profile.isKidsMode ?? false
    }

    func setProfileKidsMode(_ profile: AddonProfile?, enabled: Bool, pushCloud: Bool = true) {
        guard let profile else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        var dict = UserDefaults.standard.dictionary(forKey: kidsModeMapKey) as? [String: Bool] ?? [:]
        dict[profile.id.uuidString] = enabled
        if let idx = profile.nuvioProfileIndex {
            dict["nuvio_\(idx)"] = enabled
        }
        UserDefaults.standard.set(dict, forKey: kidsModeMapKey)
        setProfileKidsModeUpdatedAt(for: profile, ts: nowMs)
        if enabled {
            var tvDict = UserDefaults.standard.dictionary(forKey: tvModeMapKey) as? [String: Bool] ?? [:]
            tvDict[profile.id.uuidString] = false
            if let idx = profile.nuvioProfileIndex { tvDict["nuvio_\(idx)"] = false }
            UserDefaults.standard.set(tvDict, forKey: tvModeMapKey)
            setProfileTvModeUpdatedAt(for: profile, ts: nowMs)
        }
        if let i = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[i].isKidsMode = enabled
            if enabled { profiles[i].isTvMode = false }
        }
        kidsModeVersion &+= 1
        if activeProfileId == profile.id {
            homeRows = []
            heroSlides = []
            homeHero = nil
            recommendedForYou = []
            recommendedMoviesForYou = []
            recommendedSeriesForYou = []
        becauseYouWatchedTitle = nil
        becauseYouWatchedItems = []
            calendarEntries = []
            calendarLoadedAt = .distantPast
        }
        persist()
        if pushCloud {
            let updatedProf = profiles.first(where: { $0.id == profile.id }) ?? profile
            schedulePushProfileConfig(for: updatedProf, immediate: true)
        }
        if activeProfileId == profile.id {
            Task { await refreshHome() }
        }
    }

    func isProfileTvMode(_ profile: AddonProfile?) -> Bool {
        guard let profile else { return false }
        let dict = UserDefaults.standard.dictionary(forKey: tvModeMapKey) as? [String: Bool] ?? [:]
        if let v = dict[profile.id.uuidString] { return v }
        if let idx = profile.nuvioProfileIndex, let v = dict["nuvio_\(idx)"] { return v }
        return profile.isTvMode ?? false
    }

    func setProfileTvMode(_ profile: AddonProfile?, enabled: Bool, pushCloud: Bool = true) {
        guard let profile else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        var dict = UserDefaults.standard.dictionary(forKey: tvModeMapKey) as? [String: Bool] ?? [:]
        dict[profile.id.uuidString] = enabled
        if let idx = profile.nuvioProfileIndex {
            dict["nuvio_\(idx)"] = enabled
        }
        UserDefaults.standard.set(dict, forKey: tvModeMapKey)
        setProfileTvModeUpdatedAt(for: profile, ts: nowMs)
        if let i = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[i].isTvMode = enabled
        }
        tvModeVersion &+= 1
        if activeProfileId == profile.id {
            homeRows = []
            heroSlides = []
            homeHero = nil
            recommendedForYou = []
            recommendedMoviesForYou = []
            recommendedSeriesForYou = []
        becauseYouWatchedTitle = nil
        becauseYouWatchedItems = []
            tvChannels = []
            tvCategories = []
            tvSelectedCategory = "__all__"
            loadTvScopedData(for: profile)
        }
        persist()
        if pushCloud {
            let updatedProf = profiles.first(where: { $0.id == profile.id }) ?? profile
            schedulePushProfileConfig(for: updatedProf, immediate: true)
        }
        if activeProfileId == profile.id {
            Task { await refreshHome() }
        }
    }

    private func tvScopeKey(for profile: AddonProfile?) -> String {
        if let idx = profile?.nuvioProfileIndex { return "nuvio_\(idx)" }
        return profile?.id.uuidString ?? "default"
    }

    private func loadTvScopedData(for profile: AddonProfile?) {
        let k = tvScopeKey(for: profile)
        if let data = UserDefaults.standard.data(forKey: tvFavsPrefix + k),
           let list = try? JSONDecoder().decode([TvChannelItem].self, from: data) {
            tvFavorites = list
        } else {
            tvFavorites = []
        }
        if let data = UserDefaults.standard.data(forKey: tvLastPrefix + k),
           let last = try? JSONDecoder().decode(TvChannelItem.self, from: data) {
            lastTvChannel = last
        } else {
            lastTvChannel = nil
        }
        tvRecentSearches = (UserDefaults.standard.stringArray(forKey: "tv_search_hist_\(k)") ?? []).prefix(10).map { $0 }
    }

    func addTvRecentSearch(_ query: String) {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2, let profile = activeProfile else { return }
        var next = tvRecentSearches.filter { $0.caseInsensitiveCompare(clean) != .orderedSame }
        next.insert(clean, at: 0)
        tvRecentSearches = Array(next.prefix(10))
        let k = tvScopeKey(for: profile)
        UserDefaults.standard.set(tvRecentSearches, forKey: "tv_search_hist_\(k)")
    }

    func clearTvSearch() {
        tvSearchQuery = ""
        tvSearchRemoteResults = []
        isSearchingTv = false
    }

    func epgForChannel(_ ch: TvChannelItem?) -> TvChannelEpg? {
        guard let ch, !tvEpgMap.isEmpty else { return nil }
        return TvEpgService.shared.findEpg(for: ch.name, in: tvEpgMap)
    }

    func bestLogoForChannel(_ ch: TvChannelItem) -> String? {
        if let official = TvEpgService.shared.findBestLogo(for: ch.name), !official.isEmpty {
            return official
        }
        if let own = ch.logo?.trimmingCharacters(in: .whitespacesAndNewlines), !own.isEmpty {
            return own
        }
        return nil
    }

    func oqeeBadgeForChannel(_ ch: TvChannelItem?) -> TvOqeeBadgeInfo {
        TvEpgService.shared.resolveOqeeBadge(for: ch)
    }

    func refreshTvEpg(forceFull: Bool = true) {
        guard !isLoadingTvEpg else { return }
        isLoadingTvEpg = true
        Task {
            defer { Task { @MainActor in self.isLoadingTvEpg = false } }
            if tvEpgMap.isEmpty {
                let fast = await TvEpgService.shared.loadEpg(includeFullCatalog: false)
                if !fast.isEmpty {
                    await MainActor.run { self.tvEpgMap = fast }
                }
            }
            if forceFull {
                let full = await TvEpgService.shared.loadEpg(includeFullCatalog: true)
                if !full.isEmpty {
                    await MainActor.run { self.tvEpgMap = full }
                }
            }
        }
    }

    func fetchStreamsForTvChannel(_ ch: TvChannelItem) async -> [StremioStream] {
        guard let profile = activeProfile else { return [] }
        var bases: [String] = []
        if !ch.sourceBaseUrl.isEmpty { bases.append(ch.sourceBaseUrl) }
        let allUrls = [profile.manifestURL] + (profile.extraManifestURLs ?? [])
        for u in allUrls {
            let b = StremioClient.shared.baseURL(from: u)
            if !b.isEmpty && !bases.contains(b) { bases.append(b) }
        }
        for b in bases {
            if let list = try? await StremioClient.shared.fetchStreams(base: b, type: ch.type, id: ch.id), !list.isEmpty {
                let healthy = await StremioClient.shared.filterHealthyStreamsRealtime(list, isLiveTv: true, maxProbe: 8)
                if !healthy.isEmpty { return healthy }
            }
        }
        return []
    }

    func recordLastTvChannel(_ ch: TvChannelItem) {
        guard let profile = activeProfile else { return }
        lastTvChannel = ch
        let k = tvScopeKey(for: profile)
        if let data = try? JSONEncoder().encode(ch) {
            UserDefaults.standard.set(data, forKey: tvLastPrefix + k)
        }
    }

    func isTvFavorite(_ ch: TvChannelItem) -> Bool {
        tvFavorites.contains { $0.uniqueKey == ch.uniqueKey }
    }

    func toggleTvFavorite(_ ch: TvChannelItem) {
        guard let profile = activeProfile else { return }
        if let idx = tvFavorites.firstIndex(where: { $0.uniqueKey == ch.uniqueKey }) {
            tvFavorites.remove(at: idx)
        } else {
            tvFavorites.insert(ch, at: 0)
        }
        let k = tvScopeKey(for: profile)
        if let data = try? JSONEncoder().encode(tvFavorites) {
            UserDefaults.standard.set(data, forKey: tvFavsPrefix + k)
        }
        schedulePushProfileConfig(for: profile)
    }

    func openTvChannel(_ ch: TvChannelItem) {
        guard activeProfile != nil else { return }
        recordLastTvChannel(ch)
        tvStatusMessage = "Zapping vers \(ch.name)..."
        if tvEpgMap.isEmpty { refreshTvEpg(forceFull: true) }
        Task {
            let streams = await fetchStreamsForTvChannel(ch)
            if streams.isEmpty {
                tvStatusMessage = "Aucun flux en direct disponible pour \(ch.name)."
                return
            }
            tvStatusMessage = ""
            activeTvPlayback = PlaybackRequest(
                preview: ch.toMetaPreview(),
                streams: streams,
                startIndex: 0,
                subtitles: [],
                selectedSubtitle: nil,
                title: ch.name,
                episodeId: nil,
                episodeTitle: nil,
                allEpisodes: [],
                startAtSeconds: 0,
                isLiveTv: true,
                tvChannel: ch
            )
        }
    }

    func searchTvChannels(query: String) async -> [TvChannelItem] {
        guard let profile = activeProfile else { return [] }
        let urls = Array(NSOrderedSet(array: [profile.manifestURL] + (profile.extraManifestURLs ?? [])).compactMap { $0 as? String })
        var seen = Set<String>()
        var out: [TvChannelItem] = []
        for mUrl in urls {
            let base = StremioClient.shared.baseURL(from: mUrl)
            guard let mf = try? await StremioClient.shared.fetchManifest(manifestURL: mUrl) else { continue }
            let cats = (mf.catalogs ?? []).filter { $0.isSearchable && $0.isTvCatalog }.prefix(8)
            for cat in cats {
                if let metas = try? await StremioClient.shared.fetchCatalog(base: base, type: cat.type, catalogId: cat.id, search: query) {
                    for m in metas {
                        let idLow = m.id.lowercased()
                        if (idLow.hasPrefix("tt") || idLow.hasPrefix("tmdb:")) && (m.type == "movie" || m.type == "series") { continue }
                        let key = "\(m.type):\(m.id)"
                        if seen.insert(key).inserted {
                            out.append(TvChannelItem(
                                id: m.id,
                                type: m.type,
                                name: m.name,
                                logo: m.poster ?? m.background,
                                category: cat.displayName,
                                genres: m.genres ?? [],
                                channelNumber: out.count + 1,
                                sourceBaseUrl: base
                            ))
                        }
                    }
                }
            }
        }
        return out
    }

    private func titlePrefKeys(for item: MetaPreview, canonicalId: String? = nil) -> [String] {
        var keys: [String] = []
        let add: (String) -> Void = { k in
            if !k.isEmpty && !keys.contains(k) { keys.append(k) }
        }
        if let cid = canonicalId, !cid.isEmpty { add(Self.canonicalBaseId(cid)) }
        add(Self.canonicalBaseId(item.id))
        let normTitle = item.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !normTitle.isEmpty { add("title:\(item.type.lowercased()):\(normTitle)") }
        return keys
    }

    private func profileSettingsKeys(for profile: AddonProfile?) -> [String] {
        guard let profile else { return ["pinceflix_profile_settings_default"] }
        var out = ["pinceflix_profile_settings_\(profile.id.uuidString)"]
        if let idx = profile.nuvioProfileIndex {
            out.append("pinceflix_profile_settings_nuvio_\(idx)")
        }
        return out
    }

    private func profileTitleLangKeys(for profile: AddonProfile?) -> [String] {
        guard let profile else { return ["\(titleLangPrefsKey)_default"] }
        var out = ["\(titleLangPrefsKey)_\(profile.id.uuidString)"]
        if let idx = profile.nuvioProfileIndex {
            out.append("\(titleLangPrefsKey)_nuvio_\(idx)")
        }
        return out
    }

    private func profileTitleAdKeys(for profile: AddonProfile?) -> [String] {
        guard let profile else { return ["\(titleAdPrefsKey)_default"] }
        var out = ["\(titleAdPrefsKey)_\(profile.id.uuidString)"]
        if let idx = profile.nuvioProfileIndex {
            out.append("\(titleAdPrefsKey)_nuvio_\(idx)")
        }
        return out
    }

    private func scopedSearchesKey(for profileId: UUID?) -> String {
        guard let id = profileId else { return searchesKey }
        return "\(searchesKey)_\(id.uuidString)"
    }

    func preferredLanguageMode(for item: MetaPreview, canonicalId: String? = nil, originalLanguage: String? = nil) -> PlaybackLanguageMode {
        let keys = profileTitleLangKeys(for: activeProfile)
        var dict: [String: String] = [:]
        for sk in keys {
            if let d = UserDefaults.standard.dictionary(forKey: sk) as? [String: String], !d.isEmpty {
                dict = d
                break
            }
        }
        for k in titlePrefKeys(for: item, canonicalId: canonicalId) {
            if let raw = dict[k], let mode = PlaybackLanguageMode(rawValue: raw) {
                return mode
            }
        }
        if originalLanguage?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "ar" {
            return .vostfr
        }
        return playbackLanguageMode
    }

    func setPreferredLanguageMode(_ mode: PlaybackLanguageMode, for item: MetaPreview, canonicalId: String? = nil) {
        let keys = profileTitleLangKeys(for: activeProfile)
        var dict: [String: String] = [:]
        for sk in keys {
            if let d = UserDefaults.standard.dictionary(forKey: sk) as? [String: String], !d.isEmpty {
                dict = d
                break
            }
        }
        for k in titlePrefKeys(for: item, canonicalId: canonicalId) {
            dict[k] = mode.rawValue
        }
        for sk in keys {
            UserDefaults.standard.set(dict, forKey: sk)
        }
        if let prof = activeProfile { schedulePushProfileConfig(for: prof) }
    }

    func preferredAudioDesc(for item: MetaPreview, canonicalId: String? = nil) -> Bool {
        let keys = profileTitleAdKeys(for: activeProfile)
        var dict: [String: Bool] = [:]
        for sk in keys {
            if let d = UserDefaults.standard.dictionary(forKey: sk) as? [String: Bool], !d.isEmpty {
                dict = d
                break
            }
        }
        for k in titlePrefKeys(for: item, canonicalId: canonicalId) {
            if let v = dict[k] { return v }
        }
        return false
    }

    func setPreferredAudioDesc(_ enabled: Bool, for item: MetaPreview, canonicalId: String? = nil) {
        let keys = profileTitleAdKeys(for: activeProfile)
        var dict: [String: Bool] = [:]
        for sk in keys {
            if let d = UserDefaults.standard.dictionary(forKey: sk) as? [String: Bool], !d.isEmpty {
                dict = d
                break
            }
        }
        for k in titlePrefKeys(for: item, canonicalId: canonicalId) {
            dict[k] = enabled
        }
        for sk in keys {
            UserDefaults.standard.set(dict, forKey: sk)
        }
        if let prof = activeProfile { schedulePushProfileConfig(for: prof) }
    }

    private func profileLastStreamKeys(for profile: AddonProfile?) -> [String] {
        guard let profile else { return ["pinceflix_last_streams_default"] }
        var out = ["pinceflix_last_streams_\(profile.id.uuidString)"]
        if let idx = profile.nuvioProfileIndex {
            out.append("pinceflix_last_streams_nuvio_\(idx)")
        }
        return out
    }

    func saveLastUsedStream(_ stream: StremioStream, for item: MetaPreview, canonicalId: String? = nil) {
        let keys = profileLastStreamKeys(for: activeProfile)
        var dict: [String: [String: String]] = [:]
        for sk in keys {
            if let d = UserDefaults.standard.dictionary(forKey: sk) as? [String: [String: String]], !d.isEmpty {
                dict = d
                break
            }
        }
        let u = (stream.url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let sig = String("\(stream.displayName)|\(stream.displayDetails)".trimmingCharacters(in: .whitespacesAndNewlines).prefix(180))
        let entry: [String: String] = ["url": u, "sig": sig]
        for k in titlePrefKeys(for: item, canonicalId: canonicalId) {
            dict[k] = entry
        }
        if dict.count > 140 {
            let trimmed = Array(dict.keys.prefix(dict.count - 120))
            for k in trimmed { dict.removeValue(forKey: k) }
        }
        for sk in keys {
            UserDefaults.standard.set(dict, forKey: sk)
        }
    }

    func isLastUsedStream(_ stream: StremioStream, for item: MetaPreview, canonicalId: String? = nil) -> Bool {
        let keys = profileLastStreamKeys(for: activeProfile)
        var dict: [String: [String: String]] = [:]
        for sk in keys {
            if let d = UserDefaults.standard.dictionary(forKey: sk) as? [String: [String: String]], !d.isEmpty {
                dict = d
                break
            }
        }
        guard !dict.isEmpty else { return false }
        let u = (stream.url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let sig = String("\(stream.displayName)|\(stream.displayDetails)".trimmingCharacters(in: .whitespacesAndNewlines).prefix(180))
        for k in titlePrefKeys(for: item, canonicalId: canonicalId) {
            guard let e = dict[k] else { continue }
            if !u.isEmpty && e["url"] == u { return true }
            if !sig.isEmpty && e["sig"] == sig { return true }
        }
        return false
    }

    init() {
        loadSaved()
        Task { await checkForAppUpdateInBackground() }
    }

    func checkForAppUpdateInBackground() async {
        let currentVer = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "3.41.0"
        let urlStr = "https://b8df8ty7fw-art.github.io/PirateFlix/version.json?ts=\(Int(Date().timeIntervalSince1970))"
        guard let url = URL(string: urlStr) else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let info = try JSONDecoder().decode(RemoteVersionInfo.self, from: data)
            if info.version.compare(currentVer, options: .numeric) == .orderedDescending {
                availableUpdateVersion = info.version
                availableUpdateNotes = info.notes ?? ""
                #if os(tvOS)
                let fallbackDl = "https://github.com/b8df8ty7fw-art/PirateFlix/releases/latest/download/PirateFlix-tvOS.ipa"
                let rawDl = info.tvosIpaUrl
                #else
                let fallbackDl = "https://github.com/b8df8ty7fw-art/PirateFlix/releases/latest/download/PirateFlix-iOS-iPadOS-macOS.ipa"
                let rawDl = info.iosIpaUrl
                #endif
                let safeDl = (rawDl != nil && StremioClient.isTrustedUpdateURL(rawDl)) ? rawDl! : fallbackDl
                availableUpdateURL = URL(string: safeDl)
                updateDismissedForSession = false
            } else {
                availableUpdateVersion = nil
                availableUpdateNotes = ""
            }
        } catch {
            // Hors-ligne : silencieux
        }
    }

    var activeProfile: AddonProfile? {
        profiles.first { $0.id == activeProfileId } ?? profiles.first
    }

    var activeBaseURL: String? {
        activeProfile.map { StremioClient.shared.baseURL(from: $0.manifestURL) }
    }

    /// Clé API TMDB effective : strictement isolée au profil actif (jamais partagée entre profils).
    var effectiveTmdbApiKey: String? {
        if let pk = activeProfile?.tmdbApiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !pk.isEmpty {
            return pk
        }
        return nil
    }

    private func scopedHistoryKey(for profileId: UUID?) -> String {
        guard let id = profileId else { return historyKey }
        return "\(historyKey)_\(id.uuidString)"
    }

    private func scopedFavsKey(for profileId: UUID?) -> String {
        guard let id = profileId else { return favsKey }
        return "\(favsKey)_\(id.uuidString)"
    }

    private func scopedRatingsKey(for profileId: UUID?) -> String {
        guard let id = profileId else { return ratingsKey }
        return "\(ratingsKey)_\(id.uuidString)"
    }

    private func scopedWatchedKey(for profileId: UUID?) -> String {
        guard let id = profileId else { return watchedEpsKey }
        return "\(watchedEpsKey)_\(id.uuidString)"
    }

    func recordUserActivity() {
        lastUserActivityUptime = ProcessInfo.processInfo.systemUptime
    }

    private func loadProfileScopedData(for profileId: UUID?) {
        let hKey = scopedHistoryKey(for: profileId)
        if let data = UserDefaults.standard.data(forKey: hKey),
           let decoded = try? JSONDecoder().decode([WatchProgress].self, from: data) {
            watchHistory = Self.deduplicateWatchHistory(decoded)
        } else if nuvioEmail == nil,
                  let data = UserDefaults.standard.data(forKey: historyKey),
                  let decoded = try? JSONDecoder().decode([WatchProgress].self, from: data),
                  profileId == profiles.first?.id {
            watchHistory = Self.deduplicateWatchHistory(decoded)
        } else {
            watchHistory = []
        }

        let fKey = scopedFavsKey(for: profileId)
        if let data = UserDefaults.standard.data(forKey: fKey),
           let decoded = try? JSONDecoder().decode([MetaPreview].self, from: data) {
            favorites = decoded
        } else if nuvioEmail == nil,
                  let data = UserDefaults.standard.data(forKey: favsKey),
                  let decoded = try? JSONDecoder().decode([MetaPreview].self, from: data),
                  profileId == profiles.first?.id {
            favorites = decoded
        } else {
            favorites = []
        }

        traktUsername = TrackerSyncService.shared.loadTraktSession(profileId: profileId)?.username
        simklUsername = TrackerSyncService.shared.loadSimklSession(profileId: profileId)?.username

        let profObj = profiles.first(where: { $0.id == profileId })
        loadProfileScopedSettings(for: profObj)

        if let arr = UserDefaults.standard.stringArray(forKey: scopedSearchesKey(for: profileId)) {
            recentSearches = arr
        } else if profileId == profiles.first?.id,
                  let legacyArr = UserDefaults.standard.stringArray(forKey: searchesKey) {
            recentSearches = legacyArr
        } else {
            recentSearches = []
        }

        let rKey = scopedRatingsKey(for: profileId)
        if let data = UserDefaults.standard.data(forKey: rKey),
           let decoded = try? JSONDecoder().decode([String: RatedContentEntry].self, from: data) {
            contentRatings = decoded
        } else {
            contentRatings = [:]
        }
        if let wArr = UserDefaults.standard.stringArray(forKey: scopedWatchedKey(for: profileId)) {
            watchedEpisodeKeys = Set(wArr)
        } else {
            watchedEpisodeKeys = []
        }
        recommendedForYou = []
        recommendedMoviesForYou = []
        recommendedSeriesForYou = []
        becauseYouWatchedTitle = nil
        becauseYouWatchedItems = []
    }

    var continueWatchingItems: [WatchProgress] {
        Self.deduplicateWatchHistory(
            watchHistory.filter { ($0.isUpNext == true) || ($0.positionSeconds >= 5 && $0.progressFraction < 0.94) }
        )
        .filter { !($0.item.needsMetadataRepair && ($0.item.poster == nil || $0.item.poster?.isEmpty == true)) }
    }

    static func looksLikeRawMediaId(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.isEmpty { return true }
        if s.hasPrefix("tt") && s.dropFirst(2).allSatisfy(\.isNumber) { return true }
        if s.hasPrefix("tmdb:") || s.hasPrefix("kitsu:") || s.hasPrefix("mal:") || s.hasPrefix("anilist:") || s.hasPrefix("imdb:") { return true }
        if s.allSatisfy(\.isNumber) { return true }
        return false
    }

    static func canonicalBaseId(_ rawId: String) -> String {
        let s = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = s.split(separator: ":")
        if parts.count >= 3, Int(parts[parts.count - 1]) != nil, Int(parts[parts.count - 2]) != nil {
            return parts.dropLast(2).joined(separator: ":").lowercased()
        }
        return s.lowercased()
    }

    private static func mediaFamily(_ type: String) -> String {
        type.lowercased() == "movie" ? "movie" : "series"
    }

    private static func effectiveMediaFamily(_ entry: WatchProgress) -> String {
        if let ep = entry.episodeId, !ep.isEmpty { return "series" }
        if let epT = entry.episodeTitle, !epT.isEmpty { return "series" }
        return mediaFamily(entry.item.type)
    }

    private static func normalizePosterKey(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "" }
        let noQuery = raw.split(separator: "?").first.map(String.init) ?? raw
        return noQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func cleanTitleForDedup(_ raw: String) -> String {
        if looksLikeRawMediaId(raw) { return "" }
        let stripped = raw.replacingOccurrences(of: #"\s*[\(\[]\d{4}[\)\]]"#, with: "", options: .regularExpression)
        return normalizeTitleKey(stripped)
    }

    static func deduplicateWatchHistory(_ list: [WatchProgress]) -> [WatchProgress] {
        let sorted = list.sorted { $0.updatedAt > $1.updatedAt }
        var result: [WatchProgress] = []

        for entry in sorted {
            let fam = effectiveMediaFamily(entry)
            let baseId = canonicalBaseId(entry.item.id)
            let normTitle = cleanTitleForDedup(entry.item.name)
            let posterKey = normalizePosterKey(entry.item.poster)

            if let idx = result.firstIndex(where: { existing in
                // 1) Même ID canonique (ex. tt0214341 ou tmdb:12971), peu importe movie vs series
                if !baseId.isEmpty && canonicalBaseId(existing.item.id) == baseId { return true }
                // 2) Même affiche URL exacte (garantit 100 % la même œuvre même si ID ou type diffère)
                let exPoster = normalizePosterKey(existing.item.poster)
                if !posterKey.isEmpty && !exPoster.isEmpty && posterKey == exPoster { return true }
                // 3) Même titre normalisé dans la même famille (épisodes toujours considérés "series")
                let exFam = effectiveMediaFamily(existing)
                let exTitle = cleanTitleForDedup(existing.item.name)
                if exFam == fam && !normTitle.isEmpty && !exTitle.isEmpty && exTitle == normTitle { return true }
                return false
            }) {
                // Fusionner les meilleures métadonnées (vrai titre FR + affiche + ID canonique tt...) dans l'entrée la plus récente
                let win = result[idx]
                let wItem = win.item
                let oItem = entry.item
                let bestName = (!looksLikeRawMediaId(wItem.name) && !wItem.name.isEmpty) ? wItem.name : (!looksLikeRawMediaId(oItem.name) ? oItem.name : wItem.name)
                let bestId = wItem.id.hasPrefix("tt") ? wItem.id : (oItem.id.hasPrefix("tt") ? oItem.id : wItem.id)
                let metahubFallback = bestId.hasPrefix("tt") ? "https://images.metahub.space/poster/medium/\(bestId)/img" : nil
                let bestPoster = (wItem.poster?.isEmpty == false ? wItem.poster : nil)
                    ?? (oItem.poster?.isEmpty == false ? oItem.poster : nil)
                    ?? metahubFallback
                let bestBg = (wItem.background?.isEmpty == false ? wItem.background : nil)
                    ?? (oItem.background?.isEmpty == false ? oItem.background : nil)
                let mergedItem = MetaPreview(
                    id: bestId,
                    type: wItem.type,
                    name: bestName,
                    poster: bestPoster,
                    background: bestBg,
                    description: (wItem.description?.isEmpty == false ? wItem.description : oItem.description),
                    releaseInfo: (wItem.releaseInfo?.isEmpty == false ? wItem.releaseInfo : oItem.releaseInfo),
                    imdbRating: (wItem.imdbRating?.isEmpty == false ? wItem.imdbRating : oItem.imdbRating),
                    genres: (wItem.genres?.isEmpty == false ? wItem.genres : oItem.genres)
                )
                result[idx] = WatchProgress(
                    item: mergedItem,
                    episodeId: win.episodeId ?? entry.episodeId,
                    episodeTitle: win.episodeTitle ?? entry.episodeTitle,
                    positionSeconds: win.positionSeconds,
                    durationSeconds: win.durationSeconds,
                    updatedAt: win.updatedAt,
                    isUpNext: win.isUpNext
                )
            } else {
                var cleanEntry = entry
                if (cleanEntry.item.poster == nil || cleanEntry.item.poster?.isEmpty == true),
                   cleanEntry.item.id.hasPrefix("tt") {
                    let fallback = "https://images.metahub.space/poster/medium/\(cleanEntry.item.id)/img"
                    let it = cleanEntry.item
                    cleanEntry = WatchProgress(
                        item: MetaPreview(
                            id: it.id, type: it.type, name: it.name, poster: fallback,
                            background: it.background, description: it.description,
                            releaseInfo: it.releaseInfo, imdbRating: it.imdbRating, genres: it.genres
                        ),
                        episodeId: cleanEntry.episodeId,
                        episodeTitle: cleanEntry.episodeTitle,
                        positionSeconds: cleanEntry.positionSeconds,
                        durationSeconds: cleanEntry.durationSeconds,
                        updatedAt: cleanEntry.updatedAt
                    )
                }
                result.append(cleanEntry)
            }
        }
        return result
    }

    func loadSaved() {
        if let data = UserDefaults.standard.data(forKey: profilesKey),
           let decoded = try? JSONDecoder().decode([AddonProfile].self, from: data) {
            profiles = decoded
        }
        // Restaure les photos d'avatar personnalisées sauvegardées séparément (survit aux synchros Nuvio)
        let savedAvatars = UserDefaults.standard.dictionary(forKey: profileAvatarsMapKey) as? [String: String] ?? [:]
        let savedAvatarUrls = UserDefaults.standard.dictionary(forKey: profileAvatarUrlsMapKey) as? [String: String] ?? [:]
        let savedTmdbKeys = UserDefaults.standard.dictionary(forKey: profileTmdbKeysMapKey) as? [String: String] ?? [:]
        for i in profiles.indices {
            if profiles[i].avatarImageBase64 == nil {
                if let b64 = savedAvatars[profiles[i].id.uuidString], !b64.isEmpty {
                    profiles[i].avatarImageBase64 = b64
                } else if let idx = profiles[i].nuvioProfileIndex, let b64 = savedAvatars["nuvio_\(idx)"], !b64.isEmpty {
                    profiles[i].avatarImageBase64 = b64
                }
            }
            if profiles[i].avatarImageUrl == nil {
                if let u = savedAvatarUrls[profiles[i].id.uuidString], !u.isEmpty {
                    profiles[i].avatarImageUrl = u
                } else if let idx = profiles[i].nuvioProfileIndex, let u = savedAvatarUrls["nuvio_\(idx)"], !u.isEmpty {
                    profiles[i].avatarImageUrl = u
                }
            }
            if (profiles[i].tmdbApiKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                if let tk = savedTmdbKeys[profiles[i].id.uuidString], !tk.isEmpty {
                    profiles[i].tmdbApiKey = tk
                } else if let idx = profiles[i].nuvioProfileIndex, let tk = savedTmdbKeys["nuvio_\(idx)"], !tk.isEmpty {
                    profiles[i].tmdbApiKey = tk
                }
            }
        }
        // Processus inversé sur toutes les versions : d'abord sélection de profil (« Qui est-ce ? » pré-focalisé
        // sur le dernier profil utilisé), puis lancement de l'intro PINCEFLIX avec audio dès la sélection du profil !
        if let idStr = UserDefaults.standard.string(forKey: activeKey),
           let uuid = UUID(uuidString: idStr),
           profiles.contains(where: { $0.id == uuid }) {
            activeProfileId = uuid
        } else {
            activeProfileId = profiles.first?.id
        }
        showProfilePicker = true
        globalTmdbApiKey = UserDefaults.standard.string(forKey: globalTmdbKey) ?? ""
        traktClientId = UserDefaults.standard.string(forKey: traktClientIdKey) ?? ""
        traktClientSecret = UserDefaults.standard.string(forKey: traktClientSecretKey) ?? ""
        simklClientId = UserDefaults.standard.string(forKey: simklClientIdKey) ?? ""
        nuvioEmail = NuvioSyncService.shared.loadSavedSession()?.email
        migrateLegacyGlobalSettingsOnce()
        loadProfileScopedData(for: activeProfileId)
        loadTvScopedData(for: activeProfile)
        showIntroNow = false
        syncTopShelfCache()
    }

    /// Migration unique (v3.57.0) : transfère les anciens réglages globaux UNIQUEMENT vers le profil actif,
    /// afin que chaque autre profil conserve ses propres choix neutres (VF, sans recopie de VOSTFR/Voix HD).
    private func migrateLegacyGlobalSettingsOnce() {
        let migKey = "pinceflix_settings_per_profile_migrated_v357"
        guard !UserDefaults.standard.bool(forKey: migKey) else { return }
        defer { UserDefaults.standard.set(true, forKey: migKey) }
        guard let prof = activeProfile else { return }
        let keys = profileSettingsKeys(for: prof)
        if keys.contains(where: { UserDefaults.standard.dictionary(forKey: $0) != nil }) { return }

        var dict: [String: Any] = [:]
        dict["playIntroOnLaunch"] = UserDefaults.standard.object(forKey: introKey) != nil ? UserDefaults.standard.bool(forKey: introKey) : true
        dict["introSoundMode"] = UserDefaults.standard.string(forKey: introSoundKey) ?? IntroSoundMode.custom.rawValue
        dict["autoPlayFirstStream"] = UserDefaults.standard.object(forKey: autoPlayKey) != nil ? UserDefaults.standard.bool(forKey: autoPlayKey) : true
        dict["autoPlayNextEpisode"] = UserDefaults.standard.object(forKey: autoPlayNextEpKey) != nil ? UserDefaults.standard.bool(forKey: autoPlayNextEpKey) : false
        dict["autoPlayShortEpisodes"] = true
        let legacyLang: String = {
            if let raw = UserDefaults.standard.string(forKey: langModeKey) { return raw }
            if UserDefaults.standard.object(forKey: preferFrAudioKey) != nil {
                return UserDefaults.standard.bool(forKey: preferFrAudioKey) ? PlaybackLanguageMode.vf.rawValue : PlaybackLanguageMode.vostfr.rawValue
            }
            return PlaybackLanguageMode.vf.rawValue
        }()
        dict["playbackLanguageMode"] = legacyLang
        let legacyAutoReadKey = "pinceflix_auto_read_\(prof.id.uuidString)"
        let legacyAutoRead: Bool = {
            if UserDefaults.standard.object(forKey: legacyAutoReadKey) != nil { return UserDefaults.standard.bool(forKey: legacyAutoReadKey) }
            if UserDefaults.standard.object(forKey: autoReadKey) != nil { return UserDefaults.standard.bool(forKey: autoReadKey) }
            return true
        }()
        dict["autoReadSubtitles"] = legacyAutoRead
        dict["subtitleReadMode"] = UserDefaults.standard.string(forKey: readModeKey) ?? SubtitleReadMode.neural.rawValue
        let savedRate = UserDefaults.standard.float(forKey: speechRateKey)
        dict["subtitleSpeechRate"] = savedRate > 0 ? savedRate : 0.54
        dict["neuralTtsVoice"] = UserDefaults.standard.string(forKey: neuralTtsVoiceKey) ?? "fr-FR-HenriNeural"
        dict["neuralTtsVolume"] = UserDefaults.standard.object(forKey: neuralTtsVolumeKey) != nil ? min(max(UserDefaults.standard.float(forKey: neuralTtsVolumeKey), 0.10), 1.50) : 0.65
        dict["neuralTtsRate"] = UserDefaults.standard.object(forKey: neuralTtsRateKey) != nil ? min(max(UserDefaults.standard.float(forKey: neuralTtsRateKey), 0.75), 1.50) : 1.0
        let savedScale = UserDefaults.standard.double(forKey: subScaleKey)
        dict["subtitleFontScale"] = savedScale > 0 ? savedScale : 1.25
        dict["subtitleBackgroundOpacity"] = UserDefaults.standard.object(forKey: subBgOpacityKey) != nil ? min(max(UserDefaults.standard.double(forKey: subBgOpacityKey), 0.0), 1.0) : 0.0
        dict["screensaverDelaySeconds"] = UserDefaults.standard.object(forKey: screensaverDelayKey) != nil ? UserDefaults.standard.integer(forKey: screensaverDelayKey) : 300
        dict["posterCardSize"] = UserDefaults.standard.string(forKey: posterCardSizeKey) ?? PosterCardSize.standard.rawValue
        dict["audioDelayMs"] = UserDefaults.standard.object(forKey: audioDelayKey) != nil ? UserDefaults.standard.integer(forKey: audioDelayKey) : 0
        dict["headphoneAudioMode"] = UserDefaults.standard.string(forKey: headphoneAudioModeKey) ?? HeadphoneAudioMode.auto.rawValue

        for sk in keys { UserDefaults.standard.set(dict, forKey: sk) }
        if let legacyTL = UserDefaults.standard.dictionary(forKey: titleLangPrefsKey) as? [String: String], !legacyTL.isEmpty {
            for tk in profileTitleLangKeys(for: prof) { UserDefaults.standard.set(legacyTL, forKey: tk) }
        }
        if let legacyAD = UserDefaults.standard.dictionary(forKey: titleAdPrefsKey) as? [String: Bool], !legacyAD.isEmpty {
            for ak in profileTitleAdKeys(for: prof) { UserDefaults.standard.set(legacyAD, forKey: ak) }
        }
    }

    private func loadProfileScopedSettings(for profile: AddonProfile?) {
        let keys = profileSettingsKeys(for: profile)
        var found: [String: Any]? = nil
        for sk in keys {
            if let d = UserDefaults.standard.dictionary(forKey: sk), !d.isEmpty {
                found = d
                break
            }
        }
        if let d = found {
            let loadedTheme = (d["appTheme"] as? String) == "pinceflix" ? "pinceflix" : "pirateflix"
            appTheme = loadedTheme
            AppBrandTheme.activeTheme = loadedTheme
            playIntroOnLaunch = (d["playIntroOnLaunch"] as? Bool) ?? true
            introSoundMode = (d["introSoundMode"] as? String).flatMap(IntroSoundMode.init(rawValue:)) ?? .custom
            autoPlayFirstStream = (d["autoPlayFirstStream"] as? Bool) ?? true
            autoPlayNextEpisode = (d["autoPlayNextEpisode"] as? Bool) ?? false
            autoPlayShortEpisodes = (d["autoPlayShortEpisodes"] as? Bool) ?? true
            playbackLanguageMode = (d["playbackLanguageMode"] as? String).flatMap(PlaybackLanguageMode.init(rawValue:)) ?? .vf
            autoReadSubtitles = (d["autoReadSubtitles"] as? Bool) ?? false
            cinechatAutoVoice = (d["cinechatAutoVoice"] as? Bool) ?? true
            subtitleReadMode = (d["subtitleReadMode"] as? String).flatMap(SubtitleReadMode.init(rawValue:)) ?? .neural
            subtitleSpeechRate = (d["subtitleSpeechRate"] as? NSNumber)?.floatValue ?? 0.54
            neuralTtsVoice = (d["neuralTtsVoice"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "fr-FR-HenriNeural"
            neuralTtsVolume = min(max((d["neuralTtsVolume"] as? NSNumber)?.floatValue ?? 0.65, 0.10), 1.50)
            neuralTtsRate = min(max((d["neuralTtsRate"] as? NSNumber)?.floatValue ?? 1.0, 0.75), 1.50)
            subtitleFontScale = (d["subtitleFontScale"] as? NSNumber)?.doubleValue ?? 1.0
            subtitleTextOpacity = min(max((d["subtitleTextOpacity"] as? NSNumber)?.doubleValue ?? 1.0, 0.3), 1.0)
            subtitleBackgroundOpacity = min(max((d["subtitleBackgroundOpacity"] as? NSNumber)?.doubleValue ?? 0.0, 0.0), 1.0)
            adaptToScreen = (d["adaptToScreen"] as? Bool) ?? true
            hideIncompatibleQuality = (d["hideIncompatibleQuality"] as? Bool) ?? true
            maxQualityPref = (d["maxQualityPref"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "auto"
            holdSpeedRate = min(max((d["holdSpeedRate"] as? NSNumber)?.doubleValue ?? 2.0, 1.0), 3.0)
            seekPreviewEnabled = (d["seekPreviewEnabled"] as? Bool) ?? true
            screensaverDelaySeconds = (d["screensaverDelaySeconds"] as? NSNumber)?.intValue ?? 300
            if screensaverDelaySeconds <= 0 { showScreensaverNow = false }
            recordUserActivity()
            posterCardSize = (d["posterCardSize"] as? String).flatMap(PosterCardSize.init(rawValue:)) ?? .standard
            audioDelayMs = (d["audioDelayMs"] as? NSNumber)?.intValue ?? 0
            headphoneAudioMode = (d["headphoneAudioMode"] as? String).flatMap(HeadphoneAudioMode.init(rawValue:)) ?? .auto
            releaseNotificationsEnabled = (d["releaseNotificationsEnabled"] as? Bool) ?? false
            return
        }
        // Profil non encore configuré : réglages neutres par défaut (PirateFlix, VF, lecture vocale désactivée, standard)
        appTheme = "pirateflix"
        AppBrandTheme.activeTheme = "pirateflix"
        playIntroOnLaunch = true
        introSoundMode = .custom
        autoPlayFirstStream = true
        autoPlayNextEpisode = false
        autoPlayShortEpisodes = true
        playbackLanguageMode = .vf
        let legacyVoiceKey = "pinceflix_auto_read_\(profile?.id.uuidString ?? "default")"
        if UserDefaults.standard.object(forKey: legacyVoiceKey) != nil {
            autoReadSubtitles = UserDefaults.standard.bool(forKey: legacyVoiceKey)
        } else {
            autoReadSubtitles = false
        }
        cinechatAutoVoice = true
        subtitleReadMode = .neural
        subtitleSpeechRate = 0.54
        neuralTtsVoice = "fr-FR-HenriNeural"
        neuralTtsVolume = 0.65
        neuralTtsRate = 1.0
        subtitleFontScale = 1.0
        subtitleTextOpacity = 1.0
        subtitleBackgroundOpacity = 0.0
        adaptToScreen = true
        hideIncompatibleQuality = true
        maxQualityPref = "auto"
        holdSpeedRate = 2.0
        seekPreviewEnabled = true
        screensaverDelaySeconds = 300
        posterCardSize = .standard
        audioDelayMs = 0
        headphoneAudioMode = .auto
        releaseNotificationsEnabled = false
    }

    func saveAccessibilitySettings() {
        let dict: [String: Any] = [
            "appTheme": appTheme == "pinceflix" ? "pinceflix" : "pirateflix",
            "playIntroOnLaunch": playIntroOnLaunch,
            "introSoundMode": introSoundMode.rawValue,
            "autoPlayFirstStream": autoPlayFirstStream,
            "autoPlayNextEpisode": autoPlayNextEpisode,
            "autoPlayShortEpisodes": autoPlayShortEpisodes,
            "playbackLanguageMode": playbackLanguageMode.rawValue,
            "autoReadSubtitles": autoReadSubtitles,
            "cinechatAutoVoice": cinechatAutoVoice,
            "subtitleReadMode": subtitleReadMode.rawValue,
            "subtitleSpeechRate": subtitleSpeechRate,
            "neuralTtsVoice": neuralTtsVoice,
            "neuralTtsVolume": neuralTtsVolume,
            "neuralTtsRate": neuralTtsRate,
            "subtitleFontScale": subtitleFontScale,
            "subtitleTextOpacity": subtitleTextOpacity,
            "subtitleBackgroundOpacity": subtitleBackgroundOpacity,
            "adaptToScreen": adaptToScreen,
            "hideIncompatibleQuality": hideIncompatibleQuality,
            "maxQualityPref": maxQualityPref,
            "holdSpeedRate": holdSpeedRate,
            "seekPreviewEnabled": seekPreviewEnabled,
            "screensaverDelaySeconds": screensaverDelaySeconds,
            "posterCardSize": posterCardSize.rawValue,
            "audioDelayMs": audioDelayMs,
            "headphoneAudioMode": headphoneAudioMode.rawValue,
            "releaseNotificationsEnabled": releaseNotificationsEnabled
        ]
        for sk in profileSettingsKeys(for: activeProfile) {
            UserDefaults.standard.set(dict, forKey: sk)
        }
        UserDefaults.standard.set(autoReadSubtitles, forKey: "pinceflix_auto_read_\(activeProfileId?.uuidString ?? "default")")
        if let prof = activeProfile { schedulePushProfileConfig(for: prof) }
    }

    func saveTrackerCredentials(traktId: String? = nil, traktSecret: String? = nil, simklId: String? = nil, pushToNuvio: Bool = true) {
        if let tid = traktId {
            traktClientId = tid.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(traktClientId, forKey: traktClientIdKey)
        }
        if let tsec = traktSecret {
            traktClientSecret = tsec.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(traktClientSecret, forKey: traktClientSecretKey)
        }
        if let sid = simklId {
            simklClientId = sid.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(simklClientId, forKey: simklClientIdKey)
        }
        if pushToNuvio, nuvioEmail != nil {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            let tid = traktClientId
            let tsec = traktClientSecret
            let sid = simklClientId
            Task {
                await NuvioSyncService.shared.pushTrackerCredentials(
                    profileIndex: profIdx,
                    traktClientId: tid,
                    traktClientSecret: tsec,
                    simklClientId: sid
                )
            }
        }
    }

    private func saveScopedTmdbKeyMap(for profile: AddonProfile, key: String?) {
        var map = UserDefaults.standard.dictionary(forKey: profileTmdbKeysMapKey) as? [String: String] ?? [:]
        let clean = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let clean, !clean.isEmpty {
            map[profile.id.uuidString] = clean
            if let idx = profile.nuvioProfileIndex { map["nuvio_\(idx)"] = clean }
        } else {
            map.removeValue(forKey: profile.id.uuidString)
            if let idx = profile.nuvioProfileIndex { map.removeValue(forKey: "nuvio_\(idx)") }
        }
        UserDefaults.standard.set(map, forKey: profileTmdbKeysMapKey)
    }

    func saveActiveProfileTmdbApiKey(_ key: String, pushCloud: Bool = true) {
        guard let active = activeProfile,
              let idx = profiles.firstIndex(where: { $0.id == active.id }) else { return }
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        profiles[idx].tmdbApiKey = clean.isEmpty ? nil : clean
        saveScopedTmdbKeyMap(for: profiles[idx], key: profiles[idx].tmdbApiKey)
        persist()
        if pushCloud {
            schedulePushProfileConfig(for: profiles[idx])
        }
    }

    func saveGlobalTmdbApiKey(_ key: String) {
        // Strictement isolé au profil actif : ne se mélange jamais avec les autres profils
        saveActiveProfileTmdbApiKey(key)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: profilesKey)
        }
        if let id = activeProfileId {
            UserDefaults.standard.set(id.uuidString, forKey: activeKey)
        }
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: scopedFavsKey(for: activeProfileId))
        }
        if let data = try? JSONEncoder().encode(watchHistory) {
            UserDefaults.standard.set(data, forKey: scopedHistoryKey(for: activeProfileId))
        }
        if let data = try? JSONEncoder().encode(contentRatings) {
            UserDefaults.standard.set(data, forKey: scopedRatingsKey(for: activeProfileId))
        }
        UserDefaults.standard.set(Array(watchedEpisodeKeys), forKey: scopedWatchedKey(for: activeProfileId))
        UserDefaults.standard.set(recentSearches, forKey: scopedSearchesKey(for: activeProfileId))
    }

    // MARK: - Système J'aime / Je n'aime pas & Algorithme de sélection personnalisé

    func rating(for item: MetaPreview) -> ContentRating? {
        if let exact = contentRatings[item.uniqueKey]?.rating { return exact }
        let baseId = Self.canonicalBaseId(item.id)
        let fam = Self.mediaFamily(item.type)
        let norm = Self.looksLikeRawMediaId(item.name) ? "" : Self.normalizeTitleKey(item.name)
        return contentRatings.values.first { entry in
            Self.mediaFamily(entry.type) == fam && (
                (!baseId.isEmpty && Self.canonicalBaseId(entry.itemId) == baseId) ||
                (!norm.isEmpty && !Self.looksLikeRawMediaId(entry.name) && Self.normalizeTitleKey(entry.name) == norm)
            )
        }?.rating
    }

    func isLiked(_ item: MetaPreview) -> Bool {
        rating(for: item) == .liked
    }

    func isDisliked(_ item: MetaPreview) -> Bool {
        rating(for: item) == .disliked
    }

    func setRating(_ newRating: ContentRating, for item: MetaPreview) {
        let key = item.uniqueKey
        if contentRatings[key]?.rating == newRating {
            contentRatings.removeValue(forKey: key)
        } else {
            let normGenres = (StremioClient.translateGenres(item.genres) ?? item.genres ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
            contentRatings[key] = RatedContentEntry(
                key: key,
                itemId: item.id,
                type: item.type,
                name: item.name,
                genres: normGenres,
                rating: newRating,
                updatedAt: Date()
            )
        }
        persist()
        if let prof = activeProfile { schedulePushProfileConfig(for: prof) }
        Task { await refreshPersonalizedRecommendations() }
    }

    /// Calcule les poids d'affinité par genre à partir des J'aime (+3,5), Je n'aime pas (-4,0), Ma liste (+1,5) et historique (+1,0).
    func genreAffinityWeights() -> [String: Double] {
        var weights: [String: Double] = [:]
        func add(_ genres: [String]?, delta: Double) {
            let translated = StremioClient.translateGenres(genres) ?? genres ?? []
            for raw in translated {
                let g = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !g.isEmpty else { continue }
                weights[g, default: 0] += delta
            }
        }
        for entry in contentRatings.values {
            let delta: Double = (entry.rating == .liked) ? 3.5 : -4.0
            for g in entry.genres {
                weights[g, default: 0] += delta
            }
        }
        for fav in favorites { add(fav.genres, delta: 1.5) }
        for h in watchHistory { add(h.item.genres, delta: 1.0) }
        return weights
    }

    /// Score personnalisé d'un film ou d'une série (exclut fortement les titres dislikés).
    func tasteScore(for item: MetaPreview, weights: [String: Double]? = nil) -> Double {
        if let existing = contentRatings[item.uniqueKey] {
            if existing.rating == .disliked { return -1000.0 }
            if existing.rating == .liked { return 20.0 }
        }
        let w = weights ?? genreAffinityWeights()
        var score: Double = 0
        let translated = StremioClient.translateGenres(item.genres) ?? item.genres ?? []
        for raw in translated {
            let g = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            score += w[g] ?? 0
        }
        if let rStr = item.imdbRating, let r = Double(rStr) {
            score += (r - 6.0) * 0.7
        }
        return score
    }

    /// Trie une liste de candidats selon les goûts du profil en masquant tout titre disliké.
    func rankByUserTaste(_ items: [MetaPreview], excludingKeys: Set<String> = []) -> [MetaPreview] {
        let weights = genreAffinityWeights()
        var seen = Set<String>()
        let filtered = items.filter { item in
            guard !excludingKeys.contains(item.uniqueKey) else { return false }
            guard !isDisliked(item) else { return false }
            return seen.insert(item.uniqueKey).inserted
        }
        return filtered.sorted { tasteScore(for: $0, weights: weights) > tasteScore(for: $1, weights: weights) }
    }

    func relatedRecommendationsFromCatalog(for seed: MetaPreview) -> [MetaPreview] {
        let fam = Self.mediaFamily(seed.type)
        let seedBase = Self.canonicalBaseId(seed.id)
        let seedNorm = Self.normalizeTitleKey(seed.name)
        let stopWords: Set<String> = [
            "the","and","for","with","from","that","this","new","old","big","bad","good","one","two","last","first",
            "dark","king","queen","man","men","woman","girl","boy","day","night","world","life","love","dead","death",
            "war","game","house","home","city","time","story","les","des","une","pour","dans","avec","sans","sur","roi","reine"
        ]
        let seedTokens = Set(seed.name.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 4 && !stopWords.contains($0) })
        let seedGenresEn = Set((seed.genres ?? []).map(StremioClient.toCinemetaEnglishGenre).filter { !$0.isEmpty })
        let seedAnim = seedGenresEn.contains("Animation")
        let seedKorean = (seed.genres ?? []).contains(where: { $0.localizedCaseInsensitiveContains("k-drama") || $0.localizedCaseInsensitiveContains("kdrama") }) ||
            (seed.description ?? "").localizedCaseInsensitiveContains("séoul") || (seed.description ?? "").localizedCaseInsensitiveContains("corée")
        let kidsOnly = activeProfileIsKidsMode
        var seen = Set<String>([seed.uniqueKey])
        var scored: [(MetaPreview, Double)] = []
        for m in homeRows.flatMap(\.items) {
            guard Self.mediaFamily(m.type) == fam else { continue }
            guard m.poster != nil || m.background != nil else { continue }
            guard !StremioClient.isPoisonedAddonTitle(m.name) else { continue }
            guard Self.canonicalBaseId(m.id) != seedBase else { continue }
            let mNorm = Self.normalizeTitleKey(m.name)
            if !seedNorm.isEmpty && mNorm == seedNorm { continue }
            if isDisliked(m) || (kidsOnly && !StremioClient.isAllowedInKidsMode(m)) { continue }
            guard seen.insert(m.uniqueKey).inserted else { continue }
            let mGenresEn = Set((m.genres ?? []).map(StremioClient.toCinemetaEnglishGenre).filter { !$0.isEmpty })
            let mAnim = mGenresEn.contains("Animation")
            if seedAnim != mAnim { continue }
            let mKorean = (m.genres ?? []).contains(where: { $0.localizedCaseInsensitiveContains("k-drama") || $0.localizedCaseInsensitiveContains("kdrama") }) ||
                (m.description ?? "").localizedCaseInsensitiveContains("séoul") || (m.description ?? "").localizedCaseInsensitiveContains("corée")
            let mTokens = Set(m.name.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 4 && !stopWords.contains($0) })
            let commonWords = seedTokens.intersection(mTokens).count
            let ovGenres = seedGenresEn.intersection(mGenresEn)
            let specOv = ovGenres.filter { $0 != "Drama" }.count
            if seedKorean && !mKorean && specOv < 2 { continue }
            let qualifies = commonWords > 0
                || (seedKorean && mKorean && !ovGenres.isEmpty)
                || (seedGenresEn.count >= 2 && ovGenres.count >= 2)
                || (seedGenresEn.count == 1 && specOv >= 1)
            if !qualifies { continue }
            var sc = Double(commonWords) * 22.0 + Double(specOv) * 11.0 + Double(ovGenres.count) * 6.0 + (seedKorean && mKorean ? 20.0 : 0.0)
            if let rStr = m.imdbRating, let r = Double(rStr), r > 0 { sc += r * 0.1 }
            scored.append((m, sc))
        }
        return Array(scored.sorted { $0.1 > $1.1 }.map(\.0).prefix(16))
    }

    /// Met à jour les rangées « Films pour vous », « Séries pour vous » et « Parce que vous avez regardé [Nom] ».
    func refreshPersonalizedRecommendations() async {
        let apiKey = effectiveTmdbApiKey
        let likedEntries = contentRatings.values
            .filter { $0.rating == .liked }
            .sorted { $0.updatedAt > $1.updatedAt }

        func seedsFor(isMovie: Bool) -> [MetaPreview] {
            var out: [MetaPreview] = []
            var seen = Set<String>()
            func add(_ item: MetaPreview) {
                let match = isMovie ? (item.type == "movie") : (item.type == "series" || item.type == "anime")
                if match && seen.insert(item.uniqueKey).inserted { out.append(item) }
            }
            for entry in likedEntries {
                add(MetaPreview(id: entry.itemId, type: entry.type, name: entry.name, poster: nil, background: nil, description: nil, releaseInfo: nil, imdbRating: nil, genres: entry.genres))
            }
            for h in watchHistory { add(h.item) }
            for fav in favorites { add(fav) }
            return Array(out.prefix(3))
        }

        let movieSeeds = seedsFor(isMovie: true)
        let seriesSeeds = seedsFor(isMovie: false)
        let primarySeed: MetaPreview? = watchHistory.first(where: { !Self.looksLikeRawMediaId($0.item.name) && !StremioClient.isPoisonedAddonTitle($0.item.name) })?.item
            ?? likedEntries.first(where: { !StremioClient.isPoisonedAddonTitle($0.name) }).map { MetaPreview(id: $0.itemId, type: $0.type, name: $0.name, poster: nil, background: nil, description: nil, releaseInfo: nil, imdbRating: nil, genres: $0.genres) }
            ?? favorites.first(where: { !Self.looksLikeRawMediaId($0.name) && !StremioClient.isPoisonedAddonTitle($0.name) })

        async let tmdbMovies: [MetaPreview] = {
            guard !movieSeeds.isEmpty else { return [] }
            return await withTaskGroup(of: [MetaPreview].self) { group in
                for s in movieSeeds { group.addTask { await StremioClient.shared.fetchRecommendations(for: s, apiKey: apiKey) } }
                var out: [MetaPreview] = []
                for await b in group { out.append(contentsOf: b) }
                return out
            }
        }()
        async let tmdbSeries: [MetaPreview] = {
            guard !seriesSeeds.isEmpty else { return [] }
            return await withTaskGroup(of: [MetaPreview].self) { group in
                for s in seriesSeeds { group.addTask { await StremioClient.shared.fetchRecommendations(for: s, apiKey: apiKey) } }
                var out: [MetaPreview] = []
                for await b in group { out.append(contentsOf: b) }
                return out
            }
        }()
        async let primaryRecs: [MetaPreview] = {
            guard let seed = primarySeed else { return [] }
            return await StremioClient.shared.fetchRecommendations(for: seed, apiKey: apiKey)
        }()

        let (mRecs, sRecs, pRecs) = await (tmdbMovies, tmdbSeries, primaryRecs)

        if let seed = primarySeed {
            let kidsOnly = activeProfileIsKidsMode
            let seedBase = Self.canonicalBaseId(seed.id)
            let seedNorm = Self.normalizeTitleKey(seed.name)
            var seenP = Set<String>([seed.uniqueKey])
            let mergedP = (pRecs + relatedRecommendationsFromCatalog(for: seed)).filter { m in
                Self.canonicalBaseId(m.id) != seedBase &&
                    (seedNorm.isEmpty || Self.normalizeTitleKey(m.name) != seedNorm) &&
                    !isDisliked(m) &&
                    (!kidsOnly || StremioClient.isAllowedInKidsMode(m)) &&
                    seenP.insert(m.uniqueKey).inserted
            }
            if !mergedP.isEmpty {
                becauseYouWatchedTitle = seed.name
                becauseYouWatchedItems = Array(mergedP.prefix(18))
            }
        }

        var excluded = Set<String>()
        for entry in contentRatings.values { excluded.insert(entry.key) }
        for h in watchHistory { excluded.insert(h.item.uniqueKey) }

        let catalogPool = homeRows.flatMap(\.items)
        let kidsOnly = activeProfileIsKidsMode
        let moviePool = (mRecs.filter { $0.type == "movie" } + catalogPool.filter { $0.type == "movie" })
            .filter { !kidsOnly || StremioClient.isAllowedInKidsMode($0) }
        let seriesPool = (sRecs.filter { $0.type != "movie" } + catalogPool.filter { $0.type != "movie" })
            .filter { !kidsOnly || StremioClient.isAllowedInKidsMode($0) }

        let rankedMovies = Array(rankByUserTaste(moviePool, excludingKeys: excluded).prefix(32))
        let rankedSeries = Array(rankByUserTaste(seriesPool, excludingKeys: excluded).prefix(32))

        if !rankedMovies.isEmpty { recommendedMoviesForYou = rankedMovies }
        if !rankedSeries.isEmpty { recommendedSeriesForYou = rankedSeries }

        var blended: [MetaPreview] = []
        let n = max(rankedMovies.count, rankedSeries.count)
        for i in 0..<n {
            if i < rankedMovies.count { blended.append(rankedMovies[i]) }
            if i < rankedSeries.count { blended.append(rankedSeries[i]) }
            if blended.count >= 18 { break }
        }
        if !blended.isEmpty { recommendedForYou = blended }
    }

    /// Met à jour instantanément une fiche de l'historique dès que DetailView a chargé son titre/affiche réels.
    func updateHistoryItemPreview(_ enriched: MetaPreview) {
        guard !enriched.needsMetadataRepair else { return }
        var changed = false
        for i in watchHistory.indices {
            if watchHistory[i].item.uniqueKey == enriched.uniqueKey || watchHistory[i].item.id == enriched.id {
                let old = watchHistory[i]
                if old.item.needsMetadataRepair || old.item.poster == nil {
                    watchHistory[i] = WatchProgress(
                        item: enriched,
                        episodeId: old.episodeId,
                        episodeTitle: old.episodeTitle,
                        positionSeconds: old.positionSeconds,
                        durationSeconds: old.durationSeconds,
                        updatedAt: old.updatedAt
                    )
                    changed = true
                }
            }
        }
        if changed {
            persist()
            syncTopShelfCache()
        }
    }

    /// Répare en parallèle toutes les fiches « Reprendre la lecture » ou « Ma liste » qui affichent un ID brut (`tmdb:...`) ou un cadre noir.
    func repairWatchHistoryMetadata(force: Bool = false) async {
        let historyTargets = watchHistory.filter { force || $0.item.needsMetadataRepair }
        let favTargets = favorites.filter { force || $0.needsMetadataRepair }
        guard !historyTargets.isEmpty || !favTargets.isEmpty else {
            if force { metadataRepairStatus = "Toutes les affiches et titres sont déjà complets." }
            return
        }

        isRepairingMetadata = true
        if force { metadataRepairStatus = "Actualisation des affiches et titres..." }
        defer { isRepairingMetadata = false }

        let base = activeBaseURL
        let apiKey = effectiveTmdbApiKey

        // Dédupliquer par clé unique (type:id)
        var uniqueItems: [String: (type: String, id: String)] = [:]
        for h in historyTargets { uniqueItems[h.item.uniqueKey] = (h.item.type, h.item.id) }
        for f in favTargets { uniqueItems[f.uniqueKey] = (f.type, f.id) }

        let resolvedMap: [String: MetaPreview] = await withTaskGroup(of: (String, MetaPreview?).self) { group in
            for (k, info) in uniqueItems {
                group.addTask {
                    let meta = await StremioClient.shared.resolveMetaPreview(
                        base: base,
                        type: info.type,
                        id: info.id,
                        apiKey: apiKey
                    )
                    return (k, meta)
                }
            }
            var out: [String: MetaPreview] = [:]
            for await (k, meta) in group {
                if let meta { out[k] = meta }
            }
            return out
        }

        var repairedCount = 0
        for i in watchHistory.indices {
            let old = watchHistory[i]
            if let fixed = resolvedMap[old.item.uniqueKey], !fixed.needsMetadataRepair {
                watchHistory[i] = WatchProgress(
                    item: fixed,
                    episodeId: old.episodeId,
                    episodeTitle: old.episodeTitle,
                    positionSeconds: old.positionSeconds,
                    durationSeconds: old.durationSeconds,
                    updatedAt: old.updatedAt
                )
                repairedCount += 1
            }
        }
        for i in favorites.indices {
            let old = favorites[i]
            if let fixed = resolvedMap[old.uniqueKey], !fixed.needsMetadataRepair {
                favorites[i] = fixed
                repairedCount += 1
            }
        }

        let deduped = Self.deduplicateWatchHistory(watchHistory)
        if deduped.count != watchHistory.count {
            watchHistory = deduped
            repairedCount = max(repairedCount, 1)
        }

        if repairedCount > 0 {
            persist()
            syncTopShelfCache()
            metadataRepairStatus = "\(repairedCount) affiche(s) et titre(s) mis à jour."
        } else if force {
            metadataRepairStatus = "Vérification terminée."
        }
    }

    func saveProgress(
        item: MetaPreview,
        episodeId: String?,
        episodeTitle: String?,
        position: Double,
        duration: Double,
        canonicalContentId: String? = nil
    ) {
        guard position >= 5, duration > 30 else { return }
        let canonId: String = {
            if let c = canonicalContentId?.trimmingCharacters(in: .whitespacesAndNewlines), c.hasPrefix("tt") {
                return c
            }
            return item.id
        }()
        let normalizedEpId: String? = {
            guard let ep = episodeId, !ep.isEmpty else { return nil }
            if canonId.hasPrefix("tt"), !ep.hasPrefix("tt"), let (s, e) = Self.extractSeasonEpisode(from: ep) {
                return "\(canonId):\(s):\(e)"
            }
            return ep
        }()
        let canonicalItem = (canonId != item.id) ? MetaPreview(
            id: canonId,
            type: item.type,
            name: item.name,
            poster: item.poster,
            background: item.background,
            description: item.description,
            releaseInfo: item.releaseInfo,
            imdbRating: item.imdbRating,
            genres: item.genres
        ) : item

        let entry = WatchProgress(
            item: canonicalItem,
            episodeId: normalizedEpId,
            episodeTitle: episodeTitle,
            positionSeconds: position,
            durationSeconds: duration,
            updatedAt: Date()
        )
        // Persistance indéfinie du statut « Vu » dès qu'un film ou un épisode atteint >= 90 % :
        // même si l'utilisateur relance ensuite le film depuis le début, la pastille « Vu » reste affichée !
        if duration > 30, (position / duration) >= 0.90 {
            if let (s, e) = Self.extractSeasonEpisode(from: normalizedEpId) {
                for k in watchedKeysFor(item: canonicalItem, season: s, episode: e, canonicalId: canonId) {
                    watchedEpisodeKeys.insert(k)
                }
            } else if item.type == "movie" {
                for k in watchedKeysFor(item: canonicalItem, season: 0, episode: 0, canonicalId: canonId) {
                    watchedEpisodeKeys.insert(k)
                }
            }
        }
        let normTitle = Self.looksLikeRawMediaId(item.name) ? "" : Self.normalizeTitleKey(item.name)
        let fam = Self.mediaFamily(item.type)
        watchHistory.removeAll { existing in
            existing.item.uniqueKey == item.uniqueKey
                || existing.item.uniqueKey == canonicalItem.uniqueKey
                || (Self.mediaFamily(existing.item.type) == fam && Self.canonicalBaseId(existing.item.id) == Self.canonicalBaseId(canonicalItem.id))
                || (!normTitle.isEmpty && Self.mediaFamily(existing.item.type) == fam && !Self.looksLikeRawMediaId(existing.item.name) && Self.normalizeTitleKey(existing.item.name) == normTitle)
        }
        watchHistory.insert(entry, at: 0)
        watchHistory = Array(Self.deduplicateWatchHistory(watchHistory).prefix(25))
        persist()
        syncTopShelfCache()

        if nuvioEmail != nil {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            Task.detached(priority: .utility) {
                try? await NuvioSyncService.shared.pushWatchProgress(profileIndex: profIdx, progress: entry)
            }
        }
    }

    static func normalizeTitleKey(_ raw: String) -> String {
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    func savedPosition(
        for itemKey: String,
        episodeId: String?,
        alternateIds: [String] = [],
        titleHint: String? = nil
    ) -> Double {
        let itemType = itemKey.split(separator: ":").first.map(String.init) ?? ""
        var candidateKeys = Set([itemKey])
        for alt in alternateIds where !alt.isEmpty {
            candidateKeys.insert(alt.contains(":") && (alt.hasPrefix("movie:") || alt.hasPrefix("series:")) ? alt : "\(itemType):\(alt)")
        }
        let normHint = titleHint.map(Self.normalizeTitleKey) ?? ""
        func matchesItem(_ prog: WatchProgress) -> Bool {
            if candidateKeys.contains(prog.item.uniqueKey) { return true }
            if !normHint.isEmpty, prog.item.type == itemType, Self.normalizeTitleKey(prog.item.name) == normHint {
                return true
            }
            return false
        }

        func isResumable(_ prog: WatchProgress) -> Bool {
            if prog.isUpNext == true || prog.positionSeconds <= 20 { return false }
            if prog.progressFraction >= 0.90 { return false }
            if prog.durationSeconds > 30 && prog.positionSeconds >= prog.durationSeconds - 20 { return false }
            return true
        }

        let targetSE = Self.extractSeasonEpisode(from: episodeId)
        if let ep = episodeId, !ep.isEmpty {
            if let match = watchHistory.first(where: { $0.episodeId == ep }) {
                return isResumable(match) ? match.positionSeconds : 0
            }
            // Correspondance calibrée par (saison, épisode) même si l'ID diffère entre tmdb:..., tt..., Pinceflix ou Nuvio !
            if let (s, e) = targetSE,
               let match = watchHistory.first(where: {
                   guard matchesItem($0),
                         let se = Self.extractSeasonEpisode(from: $0.episodeId) else { return false }
                   return se.0 == s && se.1 == e
               }) {
                return isResumable(match) ? match.positionSeconds : 0
            }
        }
        if let match = watchHistory.first(where: { matchesItem($0) && $0.episodeId == episodeId }) {
            return isResumable(match) ? match.positionSeconds : 0
        }
        if episodeId == nil, let match = watchHistory.first(where: { matchesItem($0) && $0.episodeId == nil }) {
            return isResumable(match) ? match.positionSeconds : 0
        }
        return 0
    }

    // MARK: - Épisodes « Déjà vu » & « À suivre » automatique dans Reprendre la lecture (calibré multi-appareils Pinceflix)

    private func watchedKeysFor(item: MetaPreview, season: Int, episode: Int, canonicalId: String? = nil) -> [String] {
        var keys: [String] = []
        let base = Self.canonicalBaseId(item.id)
        if !base.isEmpty { keys.append("\(base):\(season):\(episode)") }
        if let c = canonicalId?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty {
            let cb = Self.canonicalBaseId(c)
            if !cb.isEmpty && cb != base { keys.append("\(cb):\(season):\(episode)") }
        }
        let norm = Self.cleanTitleForDedup(item.name)
        if !norm.isEmpty { keys.append("title:\(norm):\(season):\(episode)") }
        return keys
    }

    func isEpisodeWatched(item: MetaPreview, season: Int?, episode: Int?, canonicalId: String? = nil) -> Bool {
        guard let s = season, let e = episode else { return false }
        let keys = watchedKeysFor(item: item, season: s, episode: e, canonicalId: canonicalId)
        return keys.contains(where: { watchedEpisodeKeys.contains($0) })
    }

    func queueNextEpisodeInContinueWatching(
        item: MetaPreview,
        nextEpisode: VideoEpisode,
        canonicalContentId: String? = nil
    ) {
        let canonId: String = {
            if let c = canonicalContentId?.trimmingCharacters(in: .whitespacesAndNewlines), c.hasPrefix("tt") { return c }
            return item.id
        }()
        let s = nextEpisode.season ?? 1
        let e = nextEpisode.episode ?? 1
        let epId = canonId.hasPrefix("tt") ? "\(canonId):\(s):\(e)" : nextEpisode.id
        let epLabel = String(format: "À suivre • S%02dE%02d", s, e)
        let canonItem = (canonId != item.id) ? MetaPreview(
            id: canonId, type: item.type, name: item.name, poster: item.poster,
            background: item.background, description: item.description,
            releaseInfo: item.releaseInfo, imdbRating: item.imdbRating, genres: item.genres
        ) : item

        let entry = WatchProgress(
            item: canonItem,
            episodeId: epId,
            episodeTitle: epLabel,
            positionSeconds: 16,
            durationSeconds: 1800,
            updatedAt: Date(),
            isUpNext: true
        )
        watchHistory.insert(entry, at: 0)
        watchHistory = Array(Self.deduplicateWatchHistory(watchHistory).prefix(25))
        persist()
        syncTopShelfCache()

        if nuvioEmail != nil {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            Task.detached(priority: .utility) {
                try? await NuvioSyncService.shared.pushWatchProgress(profileIndex: profIdx, progress: entry)
            }
        }
    }

    func markEpisodeWatched(
        item: MetaPreview,
        episode: VideoEpisode,
        allEpisodes: [VideoEpisode],
        canonicalContentId: String? = nil
    ) {
        let s = episode.season ?? 1
        let e = episode.episode ?? 1
        for k in watchedKeysFor(item: item, season: s, episode: e, canonicalId: canonicalContentId) {
            watchedEpisodeKeys.insert(k)
        }
        let canonId = canonicalContentId?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("tt") == true ? canonicalContentId! : item.id
        let epId = canonId.hasPrefix("tt") ? "\(canonId):\(s):\(e)" : episode.id
        let canonItem = (canonId != item.id) ? MetaPreview(
            id: canonId, type: item.type, name: item.name, poster: item.poster,
            background: item.background, description: item.description,
            releaseInfo: item.releaseInfo, imdbRating: item.imdbRating, genres: item.genres
        ) : item
        let completedEntry = WatchProgress(
            item: canonItem,
            episodeId: epId,
            episodeTitle: String(format: "S%02dE%02d", s, e),
            positionSeconds: 1790,
            durationSeconds: 1800,
            updatedAt: Date().addingTimeInterval(-1.0)
        )
        scrobblePlayback(action: "stop", item: canonItem, episodeId: epId, position: 1790, duration: 1800, canonicalContentId: canonId)
        if nuvioEmail != nil {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            Task.detached(priority: .utility) {
                try? await NuvioSyncService.shared.pushWatchProgress(profileIndex: profIdx, progress: completedEntry)
            }
        }
        if let idx = allEpisodes.firstIndex(where: { $0.id == episode.id }), idx + 1 < allEpisodes.count {
            queueNextEpisodeInContinueWatching(item: item, nextEpisode: allEpisodes[idx + 1], canonicalContentId: canonicalContentId)
        } else {
            persist()
            syncTopShelfCache()
        }
    }

    func unmarkEpisodeWatched(item: MetaPreview, episode: VideoEpisode, canonicalContentId: String? = nil) {
        let s = episode.season ?? 1
        let e = episode.episode ?? 1
        for k in watchedKeysFor(item: item, season: s, episode: e, canonicalId: canonicalContentId) {
            watchedEpisodeKeys.remove(k)
        }
        persist()
        if nuvioEmail != nil {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            let canonId = canonicalContentId?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("tt") == true ? canonicalContentId! : item.id
            let epId = canonId.hasPrefix("tt") ? "\(canonId):\(s):\(e)" : episode.id
            let canonItem = (canonId != item.id) ? MetaPreview(id: canonId, type: item.type, name: item.name, poster: item.poster, background: item.background, description: item.description, releaseInfo: item.releaseInfo, imdbRating: item.imdbRating, genres: item.genres) : item
            let resetEntry = WatchProgress(item: canonItem, episodeId: epId, episodeTitle: String(format: "S%02dE%02d", s, e), positionSeconds: 0, durationSeconds: 1800, updatedAt: Date())
            Task.detached(priority: .utility) {
                try? await NuvioSyncService.shared.pushWatchProgress(profileIndex: profIdx, progress: resetEntry)
            }
        }
    }

    func isMediaWatched(item: MetaPreview, canonicalId: String? = nil) -> Bool {
        watchedKeysFor(item: item, season: 0, episode: 0, canonicalId: canonicalId).contains(where: { watchedEpisodeKeys.contains($0) })
    }

    func markMovieWatched(item: MetaPreview, canonicalContentId: String? = nil) {
        for k in watchedKeysFor(item: item, season: 0, episode: 0, canonicalId: canonicalContentId) {
            watchedEpisodeKeys.insert(k)
        }
        let canonId = canonicalContentId?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("tt") == true ? canonicalContentId! : item.id
        let canonItem = (canonId != item.id) ? MetaPreview(
            id: canonId, type: item.type, name: item.name, poster: item.poster,
            background: item.background, description: item.description,
            releaseInfo: item.releaseInfo, imdbRating: item.imdbRating, genres: item.genres
        ) : item
        let completed = WatchProgress(item: canonItem, episodeId: nil, episodeTitle: nil, positionSeconds: 6500, durationSeconds: 6600, updatedAt: Date())
        watchHistory.removeAll { Self.canonicalBaseId($0.item.id) == Self.canonicalBaseId(canonId) }
        scrobblePlayback(action: "stop", item: canonItem, episodeId: nil, position: 6500, duration: 6600, canonicalContentId: canonId)
        persist()
        syncTopShelfCache()
        if nuvioEmail != nil {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            Task.detached(priority: .utility) {
                try? await NuvioSyncService.shared.pushWatchProgress(profileIndex: profIdx, progress: completed)
            }
        }
    }

    func unmarkMovieWatched(item: MetaPreview, canonicalContentId: String? = nil) {
        for k in watchedKeysFor(item: item, season: 0, episode: 0, canonicalId: canonicalContentId) {
            watchedEpisodeKeys.remove(k)
        }
        persist()
        if nuvioEmail != nil {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            let canonId = canonicalContentId?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("tt") == true ? canonicalContentId! : item.id
            let canonItem = (canonId != item.id) ? MetaPreview(id: canonId, type: item.type, name: item.name, poster: item.poster, background: item.background, description: item.description, releaseInfo: item.releaseInfo, imdbRating: item.imdbRating, genres: item.genres) : item
            let resetEntry = WatchProgress(item: canonItem, episodeId: nil, episodeTitle: nil, positionSeconds: 0, durationSeconds: 6600, updatedAt: Date())
            Task.detached(priority: .utility) {
                try? await NuvioSyncService.shared.pushWatchProgress(profileIndex: profIdx, progress: resetEntry)
            }
        }
    }

    func markSeriesWatched(item: MetaPreview, allEpisodes: [VideoEpisode], canonicalContentId: String? = nil) {
        for k in watchedKeysFor(item: item, season: 0, episode: 0, canonicalId: canonicalContentId) {
            watchedEpisodeKeys.insert(k)
        }
        let canonId = canonicalContentId?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("tt") == true ? canonicalContentId! : item.id
        let canonItem = (canonId != item.id) ? MetaPreview(id: canonId, type: item.type, name: item.name, poster: item.poster, background: item.background, description: item.description, releaseInfo: item.releaseInfo, imdbRating: item.imdbRating, genres: item.genres) : item
        var batchToPush: [WatchProgress] = []
        let baseDate = Date().addingTimeInterval(-Double(allEpisodes.count + 4))
        for (offset, ep) in allEpisodes.enumerated() {
            let s = ep.season ?? 1
            let e = ep.episode ?? 1
            for k in watchedKeysFor(item: item, season: s, episode: e, canonicalId: canonicalContentId) {
                watchedEpisodeKeys.insert(k)
            }
            let epId = canonId.hasPrefix("tt") ? "\(canonId):\(s):\(e)" : ep.id
            batchToPush.append(WatchProgress(item: canonItem, episodeId: epId, episodeTitle: String(format: "S%02dE%02d", s, e), positionSeconds: 1790, durationSeconds: 1800, updatedAt: baseDate.addingTimeInterval(Double(offset))))
        }
        batchToPush.append(WatchProgress(item: canonItem, episodeId: nil, episodeTitle: nil, positionSeconds: 6500, durationSeconds: 6600, updatedAt: Date()))
        watchHistory.removeAll { Self.canonicalBaseId($0.item.id) == Self.canonicalBaseId(canonId) }
        persist()
        syncTopShelfCache()
        if nuvioEmail != nil && !batchToPush.isEmpty {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            let chunks = stride(from: 0, to: batchToPush.count, by: 50).map { Array(batchToPush[$0..<min($0 + 50, batchToPush.count)]) }
            Task.detached(priority: .utility) {
                for chunk in chunks {
                    try? await NuvioSyncService.shared.pushWatchProgressBatch(profileIndex: profIdx, progresses: chunk)
                }
            }
        }
    }

    func unmarkSeasonWatched(item: MetaPreview, season: Int, allEpisodes: [VideoEpisode], canonicalContentId: String? = nil) {
        let seasonEps = allEpisodes.filter { ($0.season ?? 1) == season }
        let canonId = canonicalContentId?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("tt") == true ? canonicalContentId! : item.id
        let canonItem = (canonId != item.id) ? MetaPreview(id: canonId, type: item.type, name: item.name, poster: item.poster, background: item.background, description: item.description, releaseInfo: item.releaseInfo, imdbRating: item.imdbRating, genres: item.genres) : item
        var batchToPush: [WatchProgress] = []
        for ep in seasonEps {
            let s = ep.season ?? season
            let e = ep.episode ?? 1
            for k in watchedKeysFor(item: item, season: s, episode: e, canonicalId: canonicalContentId) {
                watchedEpisodeKeys.remove(k)
            }
            let epId = canonId.hasPrefix("tt") ? "\(canonId):\(s):\(e)" : ep.id
            batchToPush.append(WatchProgress(item: canonItem, episodeId: epId, episodeTitle: String(format: "S%02dE%02d", s, e), positionSeconds: 0, durationSeconds: 1800, updatedAt: Date()))
        }
        persist()
        if nuvioEmail != nil && !batchToPush.isEmpty {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            let chunks = stride(from: 0, to: batchToPush.count, by: 50).map { Array(batchToPush[$0..<min($0 + 50, batchToPush.count)]) }
            Task.detached(priority: .utility) {
                for chunk in chunks {
                    try? await NuvioSyncService.shared.pushWatchProgressBatch(profileIndex: profIdx, progresses: chunk)
                }
            }
        }
    }

    func markEpisodesThroughWatched(
        item: MetaPreview,
        targetEpisode: VideoEpisode,
        allEpisodes: [VideoEpisode],
        canonicalContentId: String? = nil
    ) {
        let targetS = targetEpisode.season ?? 1
        let targetE = targetEpisode.episode ?? 1
        let toMark = allEpisodes.filter { ep in
            let s = ep.season ?? 1
            let e = ep.episode ?? 0
            if s == 0 && targetS > 0 { return false }
            return (s < targetS) || (s == targetS && e <= targetE)
        }
        let canonId = canonicalContentId?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("tt") == true ? canonicalContentId! : item.id
        let canonItem = (canonId != item.id) ? MetaPreview(
            id: canonId, type: item.type, name: item.name, poster: item.poster,
            background: item.background, description: item.description,
            releaseInfo: item.releaseInfo, imdbRating: item.imdbRating, genres: item.genres
        ) : item

        var batchToPush: [WatchProgress] = []
        let baseDate = Date().addingTimeInterval(-Double(toMark.count + 2))
        for (offset, ep) in toMark.enumerated() {
            let s = ep.season ?? 1
            let e = ep.episode ?? 1
            for k in watchedKeysFor(item: item, season: s, episode: e, canonicalId: canonicalContentId) {
                watchedEpisodeKeys.insert(k)
            }
            let epId = canonId.hasPrefix("tt") ? "\(canonId):\(s):\(e)" : ep.id
            batchToPush.append(WatchProgress(
                item: canonItem,
                episodeId: epId,
                episodeTitle: String(format: "S%02dE%02d", s, e),
                positionSeconds: 1790,
                durationSeconds: 1800,
                updatedAt: baseDate.addingTimeInterval(Double(offset))
            ))
        }
        if nuvioEmail != nil && !batchToPush.isEmpty {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            let chunks = stride(from: 0, to: batchToPush.count, by: 50).map { Array(batchToPush[$0..<min($0 + 50, batchToPush.count)]) }
            Task.detached(priority: .utility) {
                for chunk in chunks {
                    try? await NuvioSyncService.shared.pushWatchProgressBatch(profileIndex: profIdx, progresses: chunk)
                }
            }
        }
        if let idx = allEpisodes.firstIndex(where: { $0.id == targetEpisode.id }), idx + 1 < allEpisodes.count {
            queueNextEpisodeInContinueWatching(item: item, nextEpisode: allEpisodes[idx + 1], canonicalContentId: canonicalContentId)
        } else {
            for k in watchedKeysFor(item: item, season: 0, episode: 0, canonicalId: canonicalContentId) {
                watchedEpisodeKeys.insert(k)
            }
            persist()
            syncTopShelfCache()
        }
    }

    func isInWatchHistory(_ item: MetaPreview) -> Bool {
        let targetBase = Self.canonicalBaseId(item.id)
        return watchHistory.contains { Self.canonicalBaseId($0.item.id) == targetBase }
    }

    func removeFromWatchHistory(_ item: MetaPreview) {
        let targetBase = Self.canonicalBaseId(item.id)
        let removed = watchHistory.filter { Self.canonicalBaseId($0.item.id) == targetBase }
        watchHistory.removeAll { Self.canonicalBaseId($0.item.id) == targetBase }
        persist()
        syncTopShelfCache()
        if nuvioEmail != nil && !removed.isEmpty {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            // durationSeconds = 500 (< 1000) efface uniquement la reprise en cours sans jamais effacer le badge permanent « Déjà vu » !
            let resets = removed.map { entry in
                WatchProgress(
                    item: entry.item,
                    episodeId: entry.episodeId,
                    episodeTitle: entry.episodeTitle,
                    positionSeconds: 0,
                    durationSeconds: 500,
                    updatedAt: Date(),
                    isUpNext: false
                )
            }
            Task.detached(priority: .utility) {
                try? await NuvioSyncService.shared.pushWatchProgressBatch(profileIndex: profIdx, progresses: resets)
            }
        }
    }

    func markSeasonsThroughWatched(
        item: MetaPreview,
        targetSeason: Int,
        allEpisodes: [VideoEpisode],
        canonicalContentId: String? = nil
    ) {
        let toMark = allEpisodes.filter { ep in
            let s = ep.season ?? 1
            if s == 0 && targetSeason > 0 { return false }
            return s <= targetSeason
        }
        guard !toMark.isEmpty else { return }
        let canonId = canonicalContentId?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("tt") == true ? canonicalContentId! : item.id
        let canonItem = (canonId != item.id) ? MetaPreview(
            id: canonId, type: item.type, name: item.name, poster: item.poster,
            background: item.background, description: item.description,
            releaseInfo: item.releaseInfo, imdbRating: item.imdbRating, genres: item.genres
        ) : item

        var batchToPush: [WatchProgress] = []
        let baseDate = Date().addingTimeInterval(-Double(toMark.count + 2))
        for (offset, ep) in toMark.enumerated() {
            let s = ep.season ?? 1
            let e = ep.episode ?? 1
            for k in watchedKeysFor(item: item, season: s, episode: e, canonicalId: canonicalContentId) {
                watchedEpisodeKeys.insert(k)
            }
            let epId = canonId.hasPrefix("tt") ? "\(canonId):\(s):\(e)" : ep.id
            batchToPush.append(WatchProgress(
                item: canonItem,
                episodeId: epId,
                episodeTitle: String(format: "S%02dE%02d", s, e),
                positionSeconds: 1790,
                durationSeconds: 1800,
                updatedAt: baseDate.addingTimeInterval(Double(offset))
            ))
        }
        if nuvioEmail != nil && !batchToPush.isEmpty {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            let chunks = stride(from: 0, to: batchToPush.count, by: 50).map { Array(batchToPush[$0..<min($0 + 50, batchToPush.count)]) }
            Task.detached(priority: .utility) {
                for chunk in chunks {
                    try? await NuvioSyncService.shared.pushWatchProgressBatch(profileIndex: profIdx, progresses: chunk)
                }
            }
        }
        if let nextEp = allEpisodes.first(where: { ($0.season ?? 0) > targetSeason }) {
            queueNextEpisodeInContinueWatching(item: item, nextEpisode: nextEp, canonicalContentId: canonicalContentId)
        } else {
            for k in watchedKeysFor(item: item, season: 0, episode: 0, canonicalId: canonicalContentId) {
                watchedEpisodeKeys.insert(k)
            }
            watchHistory.removeAll { Self.canonicalBaseId($0.item.id) == Self.canonicalBaseId(canonId) }
            persist()
            syncTopShelfCache()
        }
    }

    func markSeasonWatched(
        item: MetaPreview,
        season: Int,
        allEpisodes: [VideoEpisode],
        canonicalContentId: String? = nil
    ) {
        let seasonEps = allEpisodes.filter { ($0.season ?? 1) == season }
        guard let lastEp = seasonEps.last else { return }
        let canonId = canonicalContentId?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("tt") == true ? canonicalContentId! : item.id
        let canonItem = (canonId != item.id) ? MetaPreview(
            id: canonId, type: item.type, name: item.name, poster: item.poster,
            background: item.background, description: item.description,
            releaseInfo: item.releaseInfo, imdbRating: item.imdbRating, genres: item.genres
        ) : item

        var batchToPush: [WatchProgress] = []
        let baseDate = Date().addingTimeInterval(-Double(seasonEps.count + 2))
        for (offset, ep) in seasonEps.enumerated() {
            let s = ep.season ?? season
            let e = ep.episode ?? 1
            for k in watchedKeysFor(item: item, season: s, episode: e, canonicalId: canonicalContentId) {
                watchedEpisodeKeys.insert(k)
            }
            let epId = canonId.hasPrefix("tt") ? "\(canonId):\(s):\(e)" : ep.id
            batchToPush.append(WatchProgress(
                item: canonItem,
                episodeId: epId,
                episodeTitle: String(format: "S%02dE%02d", s, e),
                positionSeconds: 1790,
                durationSeconds: 1800,
                updatedAt: baseDate.addingTimeInterval(Double(offset))
            ))
        }
        if nuvioEmail != nil && !batchToPush.isEmpty {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            Task.detached(priority: .utility) {
                try? await NuvioSyncService.shared.pushWatchProgressBatch(profileIndex: profIdx, progresses: batchToPush)
            }
        }
        if let idx = allEpisodes.firstIndex(where: { $0.id == lastEp.id }), idx + 1 < allEpisodes.count {
            queueNextEpisodeInContinueWatching(item: item, nextEpisode: allEpisodes[idx + 1], canonicalContentId: canonicalContentId)
        } else {
            for k in watchedKeysFor(item: item, season: 0, episode: 0, canonicalId: canonicalContentId) {
                watchedEpisodeKeys.insert(k)
            }
            persist()
            syncTopShelfCache()
        }
    }

    /// Synchronisation ultra-rapide (<300 ms) de la progression & Ma liste PirateFlix / Nuvio sans recharger les catalogues.
    /// Appelée au retour au premier plan (dont réveil Apple TV) et à l'ouverture d'une fiche pour rester 100 % aligné avec tous les autres appareils !
    func refreshWatchProgressQuick() async {
        guard nuvioEmail != nil else { return }
        let targetProfileId = activeProfile?.id
        let profIdx = activeProfile?.nuvioProfileIndex ?? 1
        async let remoteProgressTask = try? NuvioSyncService.shared.pullWatchProgress(profileIndex: profIdx)
        async let remoteLibTask = try? NuvioSyncService.shared.pullLibrary(profileIndex: profIdx)
        let remoteProgress = await remoteProgressTask
        let remoteLib = await remoteLibTask
        guard activeProfile?.id == targetProfileId else { return }

        var favsChanged = false
        if let remoteLib {
            let localFavMap = Dictionary(favorites.map { ($0.uniqueKey, $0) }, uniquingKeysWith: { first, _ in first })
            var freshFavs: [MetaPreview] = []
            var seenFavKeys = Set<String>()
            for item in remoteLib {
                let key = "\(item.contentType):\(item.contentId)"
                guard seenFavKeys.insert(key).inserted else { continue }
                let remotePreview = MetaPreview(
                    id: item.contentId,
                    type: item.contentType,
                    name: item.name.isEmpty ? item.contentId : item.name,
                    poster: item.poster,
                    background: item.background,
                    description: item.description,
                    releaseInfo: item.releaseInfo,
                    imdbRating: item.imdbRating.map { String(format: "%.1f", $0) },
                    genres: item.genres
                )
                if remotePreview.needsMetadataRepair, let cached = localFavMap[key], !cached.needsMetadataRepair {
                    freshFavs.append(cached)
                } else {
                    freshFavs.append(remotePreview)
                }
            }
            if freshFavs.map(\.uniqueKey) != favorites.map(\.uniqueKey) {
                favorites = freshFavs
                favsChanged = true
            }
        }

        guard let remoteProgress else {
            if favsChanged { persist() }
            return
        }

        var latestByKey: [String: NuvioWatchProgressRecord] = [:]
        var clearedOrFinishedTsByBase: [String: Int64] = [:]
        var watchedUpdated = false
        for rec in remoteProgress {
            let posSec = Double(rec.position) / 1000.0
            let durSec = Double(rec.duration) / 1000.0
            let baseCid = Self.canonicalBaseId(rec.contentId)
            if durSec > 30, (posSec / durSec) >= 0.90 {
                let wk = (rec.season != nil && rec.episode != nil) ? "\(baseCid):\(rec.season!):\(rec.episode!)" : "\(baseCid):0:0"
                if watchedEpisodeKeys.insert(wk).inserted { watchedUpdated = true }
                if rec.lastWatched > (clearedOrFinishedTsByBase[baseCid] ?? 0) {
                    clearedOrFinishedTsByBase[baseCid] = rec.lastWatched
                }
                continue
            }
            if posSec == 0, durSec > 0 {
                if durSec >= 1000 {
                    let wk = (rec.season != nil && rec.episode != nil) ? "\(baseCid):\(rec.season!):\(rec.episode!)" : "\(baseCid):0:0"
                    if watchedEpisodeKeys.remove(wk) != nil { watchedUpdated = true }
                }
                if rec.lastWatched > (clearedOrFinishedTsByBase[baseCid] ?? 0) {
                    clearedOrFinishedTsByBase[baseCid] = rec.lastWatched
                }
                continue
            }
            guard posSec >= 1, durSec > 30, (posSec / durSec) < 0.95 else { continue }
            let k = "\(rec.contentType):\(baseCid)"
            if let prev = latestByKey[k], prev.lastWatched >= rec.lastWatched { continue }
            latestByKey[k] = rec
        }

        // Eviction : si le titre a été terminé ou retiré de « Reprendre » plus récemment sur un autre appareil, ne jamais le ressusciter
        for (k, rec) in latestByKey {
            let baseCid = Self.canonicalBaseId(rec.contentId)
            if let clearedTs = clearedOrFinishedTsByBase[baseCid], rec.lastWatched + 1500 < clearedTs {
                latestByKey.removeValue(forKey: k)
            }
        }

        var merged = watchHistory
        var changed = false

        // Retirer localement les titres terminés ou supprimés plus récemment sur un autre appareil (Web / Android / iPhone)
        let beforeEvictCount = merged.count
        merged.removeAll { h in
            let baseCid = Self.canonicalBaseId(h.item.id)
            guard let clearedTs = clearedOrFinishedTsByBase[baseCid] else { return false }
            let localMs = Int64(h.updatedAt.timeIntervalSince1970 * 1000.0)
            return clearedTs > localMs + 1500
        }
        if merged.count != beforeEvictCount { changed = true }

        for (_, rec) in latestByKey {
            let posSec = Double(rec.position) / 1000.0
            let durSec = Double(rec.duration) / 1000.0
            let remoteDate = Date(timeIntervalSince1970: Double(rec.lastWatched) / 1000.0)
            let baseCid = Self.canonicalBaseId(rec.contentId)
            let epId: String?
            let epTitle: String?
            if rec.contentType == "series" || rec.season != nil || rec.episode != nil {
                if let s = rec.season, let e = rec.episode {
                    epId = rec.videoId.contains(":") ? rec.videoId : "\(rec.contentId):\(s):\(e)"
                    epTitle = String(format: "S%02dE%02d", s, e)
                } else {
                    epId = rec.videoId
                    epTitle = nil
                }
            } else {
                epId = nil
                epTitle = nil
            }
            let isQueuedNext = (epId != nil && posSec >= 1 && posSec < 15)

            if let idx = merged.firstIndex(where: { Self.canonicalBaseId($0.item.id) == baseCid }) {
                if remoteDate > merged[idx].updatedAt.addingTimeInterval(2.0) {
                    let old = merged[idx]
                    merged[idx] = WatchProgress(
                        item: old.item,
                        episodeId: epId ?? old.episodeId,
                        episodeTitle: epTitle ?? old.episodeTitle,
                        positionSeconds: posSec,
                        durationSeconds: durSec,
                        updatedAt: remoteDate,
                        isUpNext: isQueuedNext
                    )
                    changed = true
                }
            } else {
                let preview = (homeRows.flatMap(\.items) + heroSlides.map(\.item) + favorites)
                    .first(where: { Self.canonicalBaseId($0.id) == baseCid })
                    ?? MetaPreview(id: rec.contentId, type: rec.contentType, name: rec.contentId, poster: nil, background: nil, description: nil, releaseInfo: nil, imdbRating: nil, genres: nil)
                merged.append(WatchProgress(item: preview, episodeId: epId, episodeTitle: epTitle, positionSeconds: posSec, durationSeconds: durSec, updatedAt: remoteDate, isUpNext: isQueuedNext))
                changed = true
            }
        }
        if changed || watchedUpdated || favsChanged {
            if changed {
                watchHistory = Array(Self.deduplicateWatchHistory(merged).prefix(25))
                if watchHistory.contains(where: { $0.item.needsMetadataRepair }) {
                    await repairWatchHistoryMetadata(force: false)
                    watchHistory = Array(Self.deduplicateWatchHistory(watchHistory).prefix(25))
                }
            }
            persist()
            syncTopShelfCache()
        }
    }

    static func extractSeasonEpisode(from episodeId: String?) -> (Int, Int)? {
        guard let episodeId else { return nil }
        let parts = episodeId.split(separator: ":")
        guard parts.count >= 3,
              let s = Int(parts[parts.count - 2]),
              let e = Int(parts[parts.count - 1]) else { return nil }
        return (s, e)
    }

    func clearWatchHistory() {
        watchHistory = []
        persist()
        syncTopShelfCache()
    }

    /// Ferme le lecteur et la fiche en cours pour revenir directement sur l'écran d'Accueil.
    func requestReturnToHome() {
        pendingDeepLink = nil
        returnToHomeTrigger &+= 1
    }

    /// Profil principal dédié au Top Shelf Apple TV (toujours Yanis / profil #1, jamais les autres profils).
    var primaryTopShelfProfile: AddonProfile? {
        profiles.first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("Yanis") == .orderedSame })
            ?? profiles.first(where: { $0.nuvioProfileIndex == 1 })
            ?? profiles.first
    }

    /// Résout dynamiquement les App Groups signés (lit `embedded.mobileprovision` pour supporter `atvloadly`/`plumesign`).
    private func resolveTopShelfAppGroups() -> [String] {
        var result: [String] = []
        func appendUnique(_ g: String?) {
            guard let clean = g?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !clean.isEmpty,
                  !result.contains(clean) else { return }
            result.append(clean)
        }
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
        if let bid = Bundle.main.bundleIdentifier, !bid.isEmpty {
            appendUnique("group.\(bid)")
        }
        appendUnique(Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String)
        appendUnique("group.com.yanis.pinceflix.tvos")
        return result
    }

    private func primaryProfileContinueWatching() -> [WatchProgress] {
        guard let primary = primaryTopShelfProfile else { return continueWatchingItems }
        let rawHistory: [WatchProgress]
        if activeProfileId == primary.id {
            rawHistory = watchHistory
        } else if let data = UserDefaults.standard.data(forKey: scopedHistoryKey(for: primary.id)),
                  let decoded = try? JSONDecoder().decode([WatchProgress].self, from: data) {
            rawHistory = decoded
        } else {
            rawHistory = []
        }
        return Self.deduplicateWatchHistory(
            rawHistory.filter { $0.positionSeconds >= 10 && $0.progressFraction < 0.96 }
        )
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "pinceflix",
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let items = comps.queryItems ?? []
        func val(_ k: String) -> String? { items.first(where: { $0.name == k })?.value }
        guard let id = val("id"), !id.isEmpty, id.count <= 128,
              id.range(of: #"^[A-Za-z0-9:._\-]+$"#, options: .regularExpression) != nil,
              let type = val("type")?.lowercased(), ["movie", "series", "tv"].contains(type) else { return }
        let name = String((val("name") ?? id).prefix(200))
        let ep = val("ep").flatMap { $0.count <= 128 && $0.range(of: #"^[A-Za-z0-9:._\-]+$"#, options: .regularExpression) != nil ? $0 : nil }
        let bg = val("bg").flatMap { $0.lowercased().hasPrefix("https://") ? $0 : nil }
        let poster = val("poster").flatMap { $0.lowercased().hasPrefix("https://") ? $0 : nil }
        let autoPlay = (url.host?.lowercased() == "play")

        // Toujours basculer automatiquement sur le profil principal Yanis lors d'un clic depuis le Top Shelf Apple TV !
        if let primary = primaryTopShelfProfile {
            if activeProfileId != primary.id {
                activeProfileId = primary.id
                loadProfileScopedData(for: primary.id)
                persist()
                Task { await refreshHome() }
            } else if homeRows.isEmpty {
                Task { await refreshHome() }
            }
        }

        let existing = watchHistory.first(where: { $0.item.id == id && $0.item.type == type })?.item
            ?? heroSlides.first(where: { $0.item.id == id && $0.item.type == type })?.item
            ?? homeRows.flatMap(\.items).first(where: { $0.id == id && $0.type == type })

        let preview = existing ?? MetaPreview(
            id: id,
            type: type,
            name: name,
            poster: poster,
            background: bg,
            description: nil,
            releaseInfo: nil,
            imdbRating: nil,
            genres: nil
        )

        showIntroNow = false
        if activeProfile != nil {
            showProfilePicker = false
        }
        pendingDeepLink = DeepLinkTarget(preview: preview, episodeId: ep, autoPlay: autoPlay)
    }

    func syncTopShelfCache() {
        #if os(tvOS)
        struct TSEntry: Codable {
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
        struct TSPayload: Codable {
            let profileName: String?
            let history: [TSEntry]
            let featured: [TSEntry]
        }

        func topShelfDir() -> URL? {
            for grp in resolveTopShelfAppGroups() {
                if let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: grp) {
                    // CRITIQUE tvOS : écrire UNIQUEMENT dans Library/Caches/TopShelf (la racine échoue sur vrai Apple TV !)
                    let dir = base.appendingPathComponent("Library/Caches/TopShelf", isDirectory: true)
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    return dir
                }
            }
            return nil
        }

        func imageFileName(for urlStr: String?) -> String? {
            guard let urlStr, urlStr.hasPrefix("http") else { return nil }
            var hash: UInt64 = 1_469_598_103_934_665_603
            for b in urlStr.utf8 {
                hash ^= UInt64(b)
                hash &*= 1_099_511_628_211
            }
            return "ts_\(String(hash, radix: 16)).jpg"
        }

        guard let dir = topShelfDir() else { return }

        let primary = primaryTopShelfProfile
        let primaryHistory = primaryProfileContinueWatching()

        let histEntries: [TSEntry] = primaryHistory.prefix(6).map { prog in
            let pct = Int((prog.progressFraction * 100).rounded())
            let epPart = prog.episodeTitle.map { " • \($0)" } ?? ""
            let bg = prog.item.background ?? prog.item.poster
            return TSEntry(
                id: prog.item.id,
                type: prog.item.type,
                name: prog.item.name,
                episodeId: prog.episodeId,
                episodeTitle: prog.episodeTitle,
                contextBadge: "Reprendre\(epPart) • \(pct) %",
                summary: prog.item.description,
                backdropURL: bg,
                posterURL: prog.item.poster,
                localImageName: imageFileName(for: bg),
                genre: prog.item.genres?.prefix(2).joined(separator: " • "),
                year: prog.item.releaseInfo,
                progressPercent: pct
            )
        }

        var featEntries: [TSEntry] = heroSlides.prefix(10).map { slide in
            let bg = slide.item.background ?? slide.item.poster
            return TSEntry(
                id: slide.item.id,
                type: slide.item.type,
                name: slide.item.name,
                episodeId: nil,
                episodeTitle: nil,
                contextBadge: slide.badge,
                summary: slide.item.description,
                backdropURL: bg,
                posterURL: slide.item.poster,
                localImageName: imageFileName(for: bg),
                genre: slide.item.genres?.prefix(2).joined(separator: " • "),
                year: slide.item.releaseInfo,
                progressPercent: nil
            )
        }

        let cacheFile = dir.appendingPathComponent("topshelf_cache.json")
        if featEntries.isEmpty,
           let prevData = try? Data(contentsOf: cacheFile),
           let prev = try? JSONDecoder().decode(TSPayload.self, from: prevData),
           !prev.featured.isEmpty {
            featEntries = prev.featured
        }

        let payload = TSPayload(profileName: primary?.name ?? "Yanis", history: histEntries, featured: featEntries)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        if (try? data.write(to: cacheFile, options: .atomic)) != nil {
            TVTopShelfContentProvider.topShelfContentDidChange()
        }

        // Pré-télécharger les bannières JPEG dans Library/Caches/TopShelf/ pour un affichage Top Shelf instantané sans écran noir !
        let imagesToCache: [(String, String)] = (histEntries + featEntries).compactMap { entry in
            guard let url = entry.backdropURL, let fname = entry.localImageName else { return nil }
            return (url, fname)
        }
        if !imagesToCache.isEmpty {
            Task.detached(priority: .utility) {
                var downloadedAny = false
                let keepNames = Set(imagesToCache.map(\.1))
                for (urlStr, fname) in imagesToCache {
                    let dest = dir.appendingPathComponent(fname)
                    if FileManager.default.fileExists(atPath: dest.path) { continue }
                    guard let u = URL(string: urlStr) else { continue }
                    var req = URLRequest(url: u)
                    req.timeoutInterval = 10
                    if let (imgData, resp) = try? await URLSession.shared.data(for: req),
                       let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                       imgData.count > 2048 {
                        if (try? imgData.write(to: dest, options: .atomic)) != nil {
                            downloadedAny = true
                        }
                    }
                }
                // Nettoyer les anciennes images inutilisées
                if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                    for f in files where f.lastPathComponent.hasPrefix("ts_") && !keepNames.contains(f.lastPathComponent) {
                        try? FileManager.default.removeItem(at: f)
                    }
                }
                if downloadedAny {
                    await MainActor.run {
                        TVTopShelfContentProvider.topShelfContentDidChange()
                    }
                }
            }
        }
        #endif
    }

    func addRecentSearch(_ term: String) {
        let clean = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        recentSearches.removeAll { $0.caseInsensitiveCompare(clean) == .orderedSame }
        recentSearches.insert(clean, at: 0)
        if recentSearches.count > 10 {
            recentSearches = Array(recentSearches.prefix(10))
        }
        persist()
        if let prof = activeProfile { schedulePushProfileConfig(for: prof) }
    }

    func clearRecentSearches() {
        recentSearches = []
        persist()
    }

    private func isLikelyTvManifestURL(_ url: String) -> Bool {
        let low = url.lowercased()
        return low.contains("iptv") || low.contains("tv") || low.contains("m3u")
            || low.contains("xtream") || low.contains("live") || low.contains("tnt") || low.contains("freebox")
    }

    func availableCatalogSources() -> [CatalogSourceOption] {
        var out: [CatalogSourceOption] = []
        var seen = Set<String>()

        if let streamProf = profiles.first(where: { !isProfileTvMode($0) && !$0.manifestURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            ?? profiles.first(where: { !$0.manifestURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            let nonTvExtras = (streamProf.extraManifestURLs ?? []).filter { !isLikelyTvManifestURL($0) }
            out.append(CatalogSourceOption(
                id: "streaming_main",
                label: "Streaming complet (Films & Séries)",
                subtitle: "Catalogue principal (\(streamProf.name))",
                manifestURL: streamProf.manifestURL,
                extraURLs: nonTvExtras,
                isTvSource: false
            ))
            seen.insert(streamProf.manifestURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }

        if let tvProf = profiles.first(where: { isProfileTvMode($0) && !$0.manifestURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            out.append(CatalogSourceOption(
                id: "tv_live_main",
                label: "Chaînes TV en direct (Mode TV Freebox)",
                subtitle: "Catalogue TV (\(tvProf.name))",
                manifestURL: tvProf.manifestURL,
                extraURLs: tvProf.extraManifestURLs ?? [],
                isTvSource: true
            ))
            seen.insert(tvProf.manifestURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        } else if let tvExtra = profiles.flatMap({ $0.extraManifestURLs ?? [] }).first(where: { isLikelyTvManifestURL($0) }) {
            out.append(CatalogSourceOption(
                id: "tv_live_main",
                label: "Chaînes TV en direct (Mode TV Freebox)",
                subtitle: "Source TV détectée",
                manifestURL: tvExtra,
                extraURLs: [tvExtra],
                isTvSource: true
            ))
            seen.insert(tvExtra.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }

        var extraIdx = 1
        for prof in profiles {
            let allUrls = [prof.manifestURL] + (prof.extraManifestURLs ?? [])
            for raw in allUrls {
                let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty, seen.insert(clean.lowercased()).inserted else { continue }
                let host = URL(string: clean)?.host ?? "Source #\(extraIdx)"
                let tvLike = isLikelyTvManifestURL(clean)
                out.append(CatalogSourceOption(
                    id: "extra_\(extraIdx)",
                    label: tvLike ? "Source TV (\(host))" : "Catalogue additionnel (\(host))",
                    subtitle: "Issu du profil \(prof.name)",
                    manifestURL: clean,
                    extraURLs: [clean],
                    isTvSource: tvLike
                ))
                extraIdx += 1
            }
        }
        return out
    }

    private func getDeletedExtraProfileIds() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: "pf_deleted_extra_profile_ids_v1") ?? [])
    }

    private func saveDeletedExtraProfileIds(_ ids: Set<String>) {
        UserDefaults.standard.set(Array(ids), forKey: "pf_deleted_extra_profile_ids_v1")
    }

    private func stableUuid(from rawId: String) -> UUID {
        if let u = UUID(uuidString: rawId) { return u }
        var h1: UInt64 = 1_469_598_103_934_665_603
        var h2: UInt64 = 0x9E37_79B9_7F4A_7C15
        for b in rawId.utf8 {
            h1 ^= UInt64(b); h1 &*= 1_099_511_628_211
            h2 ^= UInt64(b); h2 &*= 6_364_136_223_846_793_005
        }
        let s = String(format: "%08x-%04x-4%03x-8%03x-%012x",
                       UInt32(h1 >> 32), UInt16((h1 >> 16) & 0xFFFF), UInt16(h1 & 0x0FFF),
                       UInt16((h2 >> 48) & 0x0FFF), h2 & 0xFFFF_FFFF_FFFF)
        return UUID(uuidString: s) ?? UUID()
    }

    private func pushPrimaryExtraProfilesSync() {
        guard let primary = profiles.first(where: { $0.nuvioProfileIndex == 1 }) else { return }
        schedulePushProfileConfig(for: primary, immediate: true)
    }

    func addProfile(
        name: String,
        manifestURL: String,
        colorHex: String = "#B91C1C",
        tmdbApiKey: String? = nil,
        avatarImageBase64: String? = nil,
        avatarImageUrl: String? = nil,
        extraManifestURLs: [String] = [],
        isTvMode: Bool = false,
        isKidsMode: Bool = false
    ) async {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = manifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKey = tmdbApiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAvatarUrl = avatarImageUrl?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty else { return }
        let effKids = isTvMode ? false : isKidsMode
        let cleanExtras = Array(NSOrderedSet(array: extraManifestURLs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }).compactMap { $0 as? String })
        let profile = AddonProfile(
            name: cleanName.isEmpty ? (isTvMode ? "TV" : (effKids ? "Enfant" : "Nouveau profil")) : cleanName,
            manifestURL: cleanURL,
            colorHex: colorHex,
            tmdbApiKey: (cleanKey?.isEmpty == false) ? cleanKey : nil,
            nuvioProfileIndex: nil,
            isTvMode: isTvMode,
            isKidsMode: effKids,
            extraManifestURLs: cleanExtras.isEmpty ? nil : cleanExtras,
            avatarImageBase64: (avatarImageBase64?.isEmpty == false) ? avatarImageBase64 : nil,
            avatarImageUrl: (cleanAvatarUrl?.isEmpty == false) ? cleanAvatarUrl : nil
        )
        var tvMap = UserDefaults.standard.dictionary(forKey: tvModeMapKey) as? [String: Bool] ?? [:]
        tvMap[profile.id.uuidString] = isTvMode
        UserDefaults.standard.set(tvMap, forKey: tvModeMapKey)
        var kidsMap = UserDefaults.standard.dictionary(forKey: kidsModeMapKey) as? [String: Bool] ?? [:]
        kidsMap[profile.id.uuidString] = effKids
        UserDefaults.standard.set(kidsMap, forKey: kidsModeMapKey)

        profiles.append(profile)
        saveCustomAvatarMap(for: profile, base64: profile.avatarImageBase64, url: profile.avatarImageUrl)
        saveScopedTmdbKeyMap(for: profile, key: profile.tmdbApiKey)
        activeProfileId = profile.id
        showProfilePicker = false
        loadProfileScopedData(for: profile.id)
        loadTvScopedData(for: profile)
        homeRows = []
        heroSlides = []
        homeHero = nil
        persist()
        pushPrimaryExtraProfilesSync()
        await refreshHome()
    }

    private func saveCustomAvatarMap(for profile: AddonProfile, base64: String?, url: String?) {
        var b64Map = UserDefaults.standard.dictionary(forKey: profileAvatarsMapKey) as? [String: String] ?? [:]
        var urlMap = UserDefaults.standard.dictionary(forKey: profileAvatarUrlsMapKey) as? [String: String] ?? [:]
        let cleanB64 = base64?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUrl = url?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cleanB64, !cleanB64.isEmpty {
            b64Map[profile.id.uuidString] = cleanB64
            if let idx = profile.nuvioProfileIndex { b64Map["nuvio_\(idx)"] = cleanB64 }
        } else {
            b64Map.removeValue(forKey: profile.id.uuidString)
            if let idx = profile.nuvioProfileIndex { b64Map.removeValue(forKey: "nuvio_\(idx)") }
        }
        if let cleanUrl, !cleanUrl.isEmpty {
            urlMap[profile.id.uuidString] = cleanUrl
            if let idx = profile.nuvioProfileIndex { urlMap["nuvio_\(idx)"] = cleanUrl }
        } else {
            urlMap.removeValue(forKey: profile.id.uuidString)
            if let idx = profile.nuvioProfileIndex { urlMap.removeValue(forKey: "nuvio_\(idx)") }
        }
        UserDefaults.standard.set(b64Map, forKey: profileAvatarsMapKey)
        UserDefaults.standard.set(urlMap, forKey: profileAvatarUrlsMapKey)
    }

    func updateProfileAvatar(_ profile: AddonProfile, base64: String?, imageUrl: String? = nil, colorHex: String? = nil) {
        guard let idx = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        let cleanB64 = base64?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUrl = imageUrl?.trimmingCharacters(in: .whitespacesAndNewlines)
        profiles[idx].avatarImageBase64 = (cleanB64?.isEmpty == false) ? cleanB64 : nil
        profiles[idx].avatarImageUrl = (cleanUrl?.isEmpty == false) ? cleanUrl : nil
        if let colorHex, !colorHex.isEmpty {
            profiles[idx].colorHex = colorHex
        }
        saveCustomAvatarMap(for: profiles[idx], base64: profiles[idx].avatarImageBase64, url: profiles[idx].avatarImageUrl)
        let isDel = (profiles[idx].avatarImageBase64 == nil && profiles[idx].avatarImageUrl == nil)
        setProfileAvatarMeta(for: profiles[idx], deleted: isDel, ts: Int64(Date().timeIntervalSince1970 * 1000.0))
        persist()
        schedulePushProfileConfig(for: profiles[idx], immediate: true)
    }

    func updateProfile(
        _ profile: AddonProfile,
        name: String,
        manifestURL: String,
        colorHex: String,
        tmdbApiKey: String?,
        avatarImageBase64: String? = nil,
        avatarImageUrl: String? = nil,
        updateAvatar: Bool = false,
        extraManifestURLs: [String]? = nil,
        isTvMode: Bool? = nil,
        isKidsMode: Bool? = nil
    ) {
        guard let idx = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? profile.name : name.trimmingCharacters(in: .whitespacesAndNewlines)
        profiles[idx].name = finalName
        var nameMap = UserDefaults.standard.dictionary(forKey: "pf_custom_names_map_v1") as? [String: String] ?? [:]
        nameMap[profile.id.uuidString] = finalName
        if let nIdx = profile.nuvioProfileIndex { nameMap["nuvio_\(nIdx)"] = finalName }
        UserDefaults.standard.set(nameMap, forKey: "pf_custom_names_map_v1")
        let cleanUrl = manifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanUrl.isEmpty { profiles[idx].manifestURL = cleanUrl }
        if let extras = extraManifestURLs {
            let cleanExtras = Array(NSOrderedSet(array: extras.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }).compactMap { $0 as? String })
            profiles[idx].extraManifestURLs = cleanExtras.isEmpty ? nil : cleanExtras
        }
        profiles[idx].colorHex = colorHex
        let cleanKey = tmdbApiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        profiles[idx].tmdbApiKey = (cleanKey?.isEmpty == false) ? cleanKey : nil
        saveScopedTmdbKeyMap(for: profiles[idx], key: profiles[idx].tmdbApiKey)
        if let tv = isTvMode {
            profiles[idx].isTvMode = tv
            var tvMap = UserDefaults.standard.dictionary(forKey: tvModeMapKey) as? [String: Bool] ?? [:]
            tvMap[profile.id.uuidString] = tv
            if let nIdx = profile.nuvioProfileIndex { tvMap["nuvio_\(nIdx)"] = tv }
            UserDefaults.standard.set(tvMap, forKey: tvModeMapKey)
            tvModeVersion &+= 1
        }
        if let kids = isKidsMode {
            let effKids = (isTvMode == true) ? false : kids
            profiles[idx].isKidsMode = effKids
            var kidsMap = UserDefaults.standard.dictionary(forKey: kidsModeMapKey) as? [String: Bool] ?? [:]
            kidsMap[profile.id.uuidString] = effKids
            if let nIdx = profile.nuvioProfileIndex { kidsMap["nuvio_\(nIdx)"] = effKids }
            UserDefaults.standard.set(kidsMap, forKey: kidsModeMapKey)
            kidsModeVersion &+= 1
        }
        if updateAvatar {
            let cleanB64 = avatarImageBase64?.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanUrl = avatarImageUrl?.trimmingCharacters(in: .whitespacesAndNewlines)
            profiles[idx].avatarImageBase64 = (cleanB64?.isEmpty == false) ? cleanB64 : nil
            profiles[idx].avatarImageUrl = (cleanUrl?.isEmpty == false) ? cleanUrl : nil
            saveCustomAvatarMap(for: profiles[idx], base64: profiles[idx].avatarImageBase64, url: profiles[idx].avatarImageUrl)
            let isDel = (profiles[idx].avatarImageBase64 == nil && profiles[idx].avatarImageUrl == nil)
            setProfileAvatarMeta(for: profiles[idx], deleted: isDel, ts: Int64(Date().timeIntervalSince1970 * 1000.0))
        }
        persist()
        if profiles[idx].nuvioProfileIndex != nil {
            schedulePushProfileConfig(for: profiles[idx], immediate: true)
        } else {
            pushPrimaryExtraProfilesSync()
        }
    }

    func selectProfile(_ profile: AddonProfile) async {
        let switched = (activeProfileId != profile.id)
        if switched {
            randomPickedItem = nil
            randomPickedRuntime = 0
            randomPickedAiPitch = ""
            randomSeenIds.removeAll()
            randomSeenTitles.removeAll()
            openedDetailFromRandom = false
        }
        activeProfileId = profile.id
        loadProfileScopedData(for: profile.id)
        loadTvScopedData(for: profile)
        recordUserActivity()
        if screensaverDelaySeconds <= 0 { showScreensaverNow = false }
        showProfilePicker = false
        if switched {
            homeRows = []
            heroSlides = []
            homeHero = nil
            tvChannels = []
            tvCategories = []
            tvSelectedCategory = "__all__"
        }
        showIntroNow = playIntroOnLaunch
        persist()
        if showIntroNow {
            try? await Task.sleep(nanoseconds: 280_000_000)
        }
        if nuvioEmail != nil {
            await syncAllProfileConfigsWithNuvio()
        }
        await refreshHome()
    }

    func deleteProfile(_ profile: AddonProfile) {
        profiles.removeAll { $0.id == profile.id }
        if profile.nuvioProfileIndex == nil {
            var del = getDeletedExtraProfileIds()
            del.insert(profile.id.uuidString)
            saveDeletedExtraProfileIds(del)
            pushPrimaryExtraProfilesSync()
        }
        if activeProfileId == profile.id {
            activeProfileId = profiles.first?.id
            loadProfileScopedData(for: activeProfileId)
            loadTvScopedData(for: activeProfile)
        }
        persist()
    }

    func refreshCalendar(force: Bool = false) async {
        let pid = activeProfileId
        if !force, !calendarEntries.isEmpty, calendarLoadedProfileId == pid, Date().timeIntervalSince(calendarLoadedAt) < 15 * 60 {
            return
        }
        guard !isLoadingCalendar else { return }
        isLoadingCalendar = true
        defer { isLoadingCalendar = false }
        var seen = Set<String>()
        var combined: [MetaPreview] = []
        let historyItems: [MetaPreview] = watchHistory.map { wp in
            if wp.episodeId != nil && wp.item.type.lowercased() == "movie" {
                return MetaPreview(id: wp.item.id, type: "series", name: wp.item.name, poster: wp.item.poster, background: wp.item.background, description: wp.item.description, releaseInfo: wp.item.releaseInfo, imdbRating: wp.item.imdbRating, genres: wp.item.genres)
            }
            return wp.item
        }
        for item in (favorites + historyItems) {
            let baseId = (item.id.components(separatedBy: ":").first ?? item.id).lowercased()
            let dedupKey = "\(item.type.lowercased() == "movie" ? "movie" : "series"):\(baseId)"
            if seen.insert(dedupKey).inserted { combined.append(item) }
        }
        let followedSeries = combined.filter { $0.type.lowercased() != "movie" }
        let followedMovies = combined.filter { $0.type.lowercased() == "movie" }
        let list = await CalendarService.loadCalendar(
            followedSeries: followedSeries,
            followedMovies: followedMovies,
            tmdbApiKey: effectiveTmdbApiKey,
            genreWeights: genreAffinityWeights(),
            kidsMode: activeProfileIsKidsMode
        )
        calendarEntries = list
        calendarLoadedAt = Date()
        calendarLoadedProfileId = pid
        if releaseNotificationsEnabled {
            if let banner = ReleaseNotificationManager.shared.checkAndSchedule(entries: list) {
                releaseAlertBanner = banner
            }
        }
    }

    func testOrCheckReleaseNotifications() async {
        await refreshCalendar(force: calendarEntries.isEmpty)
        let msg = ReleaseNotificationManager.shared.sendTestOrCheck(entries: calendarEntries)
        releaseAlertBanner = msg
    }

    func toggleFavorite(_ item: MetaPreview) {
        let removed: Bool
        if let idx = favorites.firstIndex(where: { $0.uniqueKey == item.uniqueKey }) {
            favorites.remove(at: idx)
            removed = true
        } else {
            favorites.insert(item, at: 0)
            removed = false
        }
        persist()
        let profId = activeProfileId
        if nuvioEmail != nil {
            let profIdx = activeProfile?.nuvioProfileIndex ?? 1
            let favSnapshot = favorites
            Task {
                try? await NuvioSyncService.shared.pushLibrary(profileIndex: profIdx, items: favSnapshot)
            }
        }
        if traktUsername != nil, !traktClientId.isEmpty, !traktClientSecret.isEmpty {
            let cid = traktClientId
            let csec = traktClientSecret
            Task {
                await TrackerSyncService.shared.pushTraktWatchlist(
                    item: item,
                    remove: removed,
                    clientId: cid,
                    clientSecret: csec,
                    profileId: profId
                )
            }
        }
        if !removed, simklUsername != nil, !simklClientId.isEmpty {
            let sid = simklClientId
            Task {
                await TrackerSyncService.shared.pushSimklWatchlist(
                    item: item,
                    clientId: sid,
                    profileId: profId
                )
            }
        }
    }

    /// Scrobble officiel Play / Pause / Stop vers Trakt & Simkl (uniquement sur changements d'état réels).
    func scrobblePlayback(
        action: String,
        item: MetaPreview,
        episodeId: String?,
        position: Double,
        duration: Double,
        canonicalContentId: String? = nil
    ) {
        guard duration > 30 else { return }
        let pct = max(0.0, min(100.0, (position / duration) * 100.0))
        let profId = activeProfileId
        let effectiveItem: MetaPreview = {
            if let c = canonicalContentId, c.hasPrefix("tt"), c != item.id {
                return MetaPreview(id: c, type: item.type, name: item.name, poster: item.poster, background: item.background, description: item.description, releaseInfo: item.releaseInfo, imdbRating: item.imdbRating, genres: item.genres)
            }
            return item
        }()
        if traktUsername != nil, !traktClientId.isEmpty, !traktClientSecret.isEmpty {
            let cid = traktClientId
            let csec = traktClientSecret
            Task.detached(priority: .utility) {
                await TrackerSyncService.shared.scrobbleTrakt(
                    action: action,
                    item: effectiveItem,
                    episodeId: episodeId,
                    progressPercent: pct,
                    clientId: cid,
                    clientSecret: csec,
                    profileId: profId
                )
            }
        }
        if simklUsername != nil, !simklClientId.isEmpty {
            let sid = simklClientId
            Task.detached(priority: .utility) {
                await TrackerSyncService.shared.scrobbleSimkl(
                    action: action,
                    item: effectiveItem,
                    episodeId: episodeId,
                    progressPercent: pct,
                    clientId: sid,
                    profileId: profId
                )
            }
        }
    }

    // MARK: - Liaison QR Code & Synchronisation Trakt + Simkl

    func cancelTraktQRLogin() {
        traktQRPollTask?.cancel()
        traktQRPollTask = nil
        traktQRSession = nil
    }

    func signOutTrakt() {
        cancelTraktQRLogin()
        TrackerSyncService.shared.saveTraktSession(nil, profileId: activeProfileId)
        traktUsername = nil
        traktStatus = "Compte Trakt déconnecté."
    }

    func startTraktQRLogin() {
        cancelTraktQRLogin()
        let cid = traktClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        let csec = traktClientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty, !csec.isEmpty else {
            traktStatus = "Renseignez d'abord votre Client ID et Client Secret Trakt (ou synchronisez Nuvio)."
            return
        }
        let profId = activeProfileId
        traktStatus = "Génération du QR code Trakt..."

        traktQRPollTask = Task {
            do {
                let qr = try await TrackerSyncService.shared.startTraktDeviceAuth(clientId: cid)
                guard !Task.isCancelled else { return }
                traktQRSession = qr
                traktStatus = "Scannez le QR code ou ouvrez \(qr.verificationURI) et validez le code \(qr.userCode)."

                var intervalSec = max(3, qr.intervalSeconds)
                for _ in 0..<120 {
                    try? await Task.sleep(nanoseconds: UInt64(intervalSec) * 1_000_000_000)
                    guard !Task.isCancelled else { return }
                    let outcome = await TrackerSyncService.shared.pollTraktDeviceToken(
                        qr: qr,
                        clientId: cid,
                        clientSecret: csec,
                        profileId: profId
                    )
                    switch outcome {
                    case .approvedTrakt(let sess):
                        traktUsername = sess.username
                        traktQRSession = nil
                        traktStatus = "Connecté à Trakt (@\(sess.username)) ! Synchronisation..."
                        await syncWithTrakt()
                        return
                    case .slowDown:
                        intervalSec = min(15, intervalSec + 2)
                    case .expired:
                        traktQRSession = nil
                        traktStatus = "Code Trakt expiré. Générez un nouveau QR code."
                        return
                    case .denied:
                        traktQRSession = nil
                        traktStatus = "Autorisation Trakt refusée."
                        return
                    case .failed(let msg):
                        traktQRSession = nil
                        traktStatus = "Trakt : \(msg)"
                        return
                    case .pending, .approvedSimkl:
                        continue
                    }
                }
                traktQRSession = nil
                traktStatus = "Délai Trakt dépassé. Réessayez."
            } catch {
                if !Task.isCancelled {
                    traktQRSession = nil
                    traktStatus = error.localizedDescription
                }
            }
        }
    }

    func syncWithTrakt() async {
        guard traktUsername != nil, !traktClientId.isEmpty, !traktClientSecret.isEmpty else { return }
        isSyncingTrakt = true
        defer { isSyncingTrakt = false }
        let profId = activeProfileId
        let cid = traktClientId
        let csec = traktClientSecret

        async let playbackTask = TrackerSyncService.shared.pullTraktPlayback(clientId: cid, clientSecret: csec, profileId: profId)
        async let watchlistTask = TrackerSyncService.shared.pullTraktWatchlist(clientId: cid, clientSecret: csec, profileId: profId)
        let playback = await playbackTask
        let watchlist = await watchlistTask

        await mergeExternalTrackerData(playback: playback, watchlist: watchlist)
        let fmt = DateFormatter()
        fmt.timeStyle = .short
        traktStatus = "Synchronisé avec Trakt (\(playback.count) en cours • \(watchlist.count) liste • \(fmt.string(from: Date())))"
    }

    func cancelSimklQRLogin() {
        simklQRPollTask?.cancel()
        simklQRPollTask = nil
        simklQRSession = nil
    }

    func signOutSimkl() {
        cancelSimklQRLogin()
        TrackerSyncService.shared.saveSimklSession(nil, profileId: activeProfileId)
        simklUsername = nil
        simklStatus = "Compte Simkl déconnecté."
    }

    func startSimklQRLogin() {
        cancelSimklQRLogin()
        let sid = simklClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sid.isEmpty else {
            simklStatus = "Renseignez d'abord votre Client ID Simkl (ou synchronisez Nuvio)."
            return
        }
        let profId = activeProfileId
        simklStatus = "Génération du QR code Simkl..."

        simklQRPollTask = Task {
            do {
                let qr = try await TrackerSyncService.shared.startSimklPinAuth(clientId: sid)
                guard !Task.isCancelled else { return }
                simklQRSession = qr
                simklStatus = "Scannez le QR code ou ouvrez \(qr.verificationURI) et entrez le code \(qr.userCode)."

                var intervalSec = max(3, qr.intervalSeconds)
                for _ in 0..<150 {
                    try? await Task.sleep(nanoseconds: UInt64(intervalSec) * 1_000_000_000)
                    guard !Task.isCancelled else { return }
                    let outcome = await TrackerSyncService.shared.pollSimklPinToken(
                        qr: qr,
                        clientId: sid,
                        profileId: profId
                    )
                    switch outcome {
                    case .approvedSimkl(let sess):
                        simklUsername = sess.username
                        simklQRSession = nil
                        simklStatus = "Connecté à Simkl (@\(sess.username)) ! Synchronisation..."
                        await syncWithSimkl()
                        return
                    case .slowDown:
                        intervalSec = min(15, intervalSec + 2)
                    case .expired:
                        simklQRSession = nil
                        simklStatus = "Code Simkl expiré. Générez un nouveau QR code."
                        return
                    case .denied:
                        simklQRSession = nil
                        simklStatus = "Autorisation Simkl refusée."
                        return
                    case .failed(let msg):
                        simklQRSession = nil
                        simklStatus = "Simkl : \(msg)"
                        return
                    case .pending, .approvedTrakt:
                        continue
                    }
                }
                simklQRSession = nil
                simklStatus = "Délai Simkl dépassé. Réessayez."
            } catch {
                if !Task.isCancelled {
                    simklQRSession = nil
                    simklStatus = error.localizedDescription
                }
            }
        }
    }

    func syncWithSimkl() async {
        guard simklUsername != nil, !simklClientId.isEmpty else { return }
        isSyncingSimkl = true
        defer { isSyncingSimkl = false }
        let profId = activeProfileId
        let sid = simklClientId

        async let playbackTask = TrackerSyncService.shared.pullSimklPlayback(clientId: sid, profileId: profId)
        async let watchlistTask = TrackerSyncService.shared.pullSimklWatchlist(clientId: sid, profileId: profId)
        let playback = await playbackTask
        let watchlist = await watchlistTask

        await mergeExternalTrackerData(playback: playback, watchlist: watchlist)
        let fmt = DateFormatter()
        fmt.timeStyle = .short
        simklStatus = "Synchronisé avec Simkl (\(playback.count) en cours • \(watchlist.count) liste • \(fmt.string(from: Date())))"
    }

    private func mergeExternalTrackerData(playback: [TrackerPlaybackEntry], watchlist: [TrackerWatchlistEntry]) async {
        guard !playback.isEmpty || !watchlist.isEmpty else { return }
        var changed = false
        let existingFavKeys = Set(favorites.map(\.uniqueKey))
        var favKeys = existingFavKeys

        for w in watchlist.prefix(60) {
            let key = "\(w.contentType):\(w.contentId)"
            guard !favKeys.contains(key) else { continue }
            favKeys.insert(key)
            favorites.append(MetaPreview(
                id: w.contentId,
                type: w.contentType,
                name: w.title,
                poster: nil,
                background: nil,
                description: nil,
                releaseInfo: w.year,
                imdbRating: nil,
                genres: nil
            ))
            changed = true
        }

        for p in playback.prefix(25) {
            let key = "\(p.contentType):\(p.contentId)"
            let epId: String?
            let epTitle: String?
            if p.contentType != "movie", let s = p.season, let e = p.episode {
                epId = "\(p.contentId):\(s):\(e)"
                epTitle = String(format: "S%02dE%02d", s, e)
            } else {
                epId = nil
                epTitle = nil
            }
            // Durée estimée standard si aucune durée locale (permet de reprendre au bon % dès le chargement)
            let existing = watchHistory.first(where: { $0.item.uniqueKey == key })
            if let existing, existing.updatedAt >= p.updatedAt {
                continue
            }
            let estDuration: Double = existing?.durationSeconds ?? (p.contentType == "movie" ? 6600 : 1800)
            let estPos = max(15, (p.progressPercent / 100.0) * estDuration)
            let preview = existing?.item ?? MetaPreview(
                id: p.contentId,
                type: p.contentType,
                name: p.title,
                poster: nil,
                background: nil,
                description: nil,
                releaseInfo: nil,
                imdbRating: nil,
                genres: nil
            )
            let entry = WatchProgress(
                item: preview,
                episodeId: epId,
                episodeTitle: epTitle,
                positionSeconds: estPos,
                durationSeconds: estDuration,
                updatedAt: p.updatedAt
            )
            watchHistory.removeAll { $0.item.uniqueKey == key }
            watchHistory.append(entry)
            changed = true
        }

        if changed {
            watchHistory = Array(Self.deduplicateWatchHistory(watchHistory).prefix(25))
            persist()
            await repairWatchHistoryMetadata(force: false)
            watchHistory = Array(Self.deduplicateWatchHistory(watchHistory).prefix(25))
            syncTopShelfCache()
        }
    }

    private func clearNuvioAccountScopedLocalState() {
        let defaults = UserDefaults.standard
        var tvMap = defaults.dictionary(forKey: tvModeMapKey) as? [String: Bool] ?? [:]
        var kidsMap = defaults.dictionary(forKey: kidsModeMapKey) as? [String: Bool] ?? [:]
        var avMap = defaults.dictionary(forKey: profileAvatarsMapKey) as? [String: String] ?? [:]
        var avUrlMap = defaults.dictionary(forKey: profileAvatarUrlsMapKey) as? [String: String] ?? [:]
        var tmdbMap = defaults.dictionary(forKey: profileTmdbKeysMapKey) as? [String: String] ?? [:]
        let oldNuvioIds = Set(profiles.filter { $0.nuvioProfileIndex != nil }.map { $0.id.uuidString })
        for k in Array(tvMap.keys) where k.hasPrefix("nuvio_") || oldNuvioIds.contains(k) { tvMap.removeValue(forKey: k) }
        for k in Array(kidsMap.keys) where k.hasPrefix("nuvio_") || oldNuvioIds.contains(k) { kidsMap.removeValue(forKey: k) }
        for k in Array(avMap.keys) where k.hasPrefix("nuvio_") || oldNuvioIds.contains(k) { avMap.removeValue(forKey: k) }
        for k in Array(avUrlMap.keys) where k.hasPrefix("nuvio_") || oldNuvioIds.contains(k) { avUrlMap.removeValue(forKey: k) }
        for k in Array(tmdbMap.keys) where k.hasPrefix("nuvio_") || oldNuvioIds.contains(k) { tmdbMap.removeValue(forKey: k) }
        defaults.set(tvMap, forKey: tvModeMapKey)
        defaults.set(kidsMap, forKey: kidsModeMapKey)
        defaults.set(avMap, forKey: profileAvatarsMapKey)
        defaults.set(avUrlMap, forKey: profileAvatarUrlsMapKey)
        defaults.set(tmdbMap, forKey: profileTmdbKeysMapKey)
        for idx in 1...10 {
            defaults.removeObject(forKey: "pf_cfg_ts_nuvio_\(idx)")
            defaults.removeObject(forKey: "pf_tv_mode_ts_nuvio_\(idx)")
            defaults.removeObject(forKey: "pf_kids_mode_ts_nuvio_\(idx)")
            defaults.removeObject(forKey: "pf_avatar_del_nuvio_\(idx)")
            defaults.removeObject(forKey: "pf_avatar_ts_nuvio_\(idx)")
        }
        for uid in oldNuvioIds {
            defaults.removeObject(forKey: "pf_cfg_ts_\(uid)")
            defaults.removeObject(forKey: "pf_tv_mode_ts_\(uid)")
            defaults.removeObject(forKey: "pf_kids_mode_ts_\(uid)")
        }
        profiles.removeAll { $0.nuvioProfileIndex != nil }
        if activeProfileId == nil || !profiles.contains(where: { $0.id == activeProfileId }) {
            activeProfileId = profiles.first?.id
        }
        tvModeVersion &+= 1
        kidsModeVersion &+= 1
        persist()
    }

    private func prepareAccountSwitchIfNeeded(newEmail: String?) {
        let cleanNew = (newEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let prev = (UserDefaults.standard.string(forKey: "pf_last_nuvio_email") ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !cleanNew.isEmpty && !prev.isEmpty && prev != cleanNew {
            clearNuvioAccountScopedLocalState()
        }
        if !cleanNew.isEmpty {
            UserDefaults.standard.set(cleanNew, forKey: "pf_last_nuvio_email")
        }
    }

    // MARK: - Synchronisation Compte Nuvio (Apple TV / iPhone / iPad / Mac / Web)
    func signInNuvio(email: String, password: String) async {
        isSyncingNuvio = true
        nuvioSyncStatus = "Connexion à Nuvio..."
        defer { isSyncingNuvio = false }
        do {
            let sess = try await NuvioSyncService.shared.signIn(email: email, password: password)
            prepareAccountSwitchIfNeeded(newEmail: sess.email)
            nuvioEmail = sess.email
            nuvioSyncStatus = "Connecté ! Import des profils et de l'historique..."
            await syncWithNuvio(pullProfiles: true)
            if activeProfile != nil {
                showProfilePicker = false
                await refreshHome()
            }
        } catch {
            nuvioSyncStatus = "Erreur : \(error.localizedDescription)"
        }
    }

    func signOutNuvio() {
        cancelNuvioQRLogin()
        NuvioSyncService.shared.signOut()
        nuvioEmail = nil
        clearNuvioAccountScopedLocalState()
        UserDefaults.standard.removeObject(forKey: "pf_last_nuvio_email")
        nuvioSyncStatus = "Déconnecté de Nuvio."
    }

    func cancelNuvioQRLogin() {
        nuvioQRPollTask?.cancel()
        nuvioQRPollTask = nil
        nuvioQRSession = nil
        nuvioQRStatus = ""
    }

    func startNuvioQRLogin() {
        cancelNuvioQRLogin()
        nuvioQRStatus = "Génération du QR code Nuvio..."
        #if os(tvOS)
        let devName = "PirateFlix Apple TV"
        #else
        let devName = "PirateFlix iOS/iPadOS"
        #endif

        nuvioQRPollTask = Task {
            do {
                let qr = try await NuvioSyncService.shared.startQRLogin(deviceName: devName)
                guard !Task.isCancelled else { return }
                nuvioQRSession = qr
                nuvioQRStatus = "Scannez le QR code avec votre téléphone ou allez sur \(qr.verificationURI) et entrez le code \(qr.userCode)."

                let intervalNs = UInt64(max(2, qr.pollIntervalSeconds)) * 1_000_000_000
                for _ in 0..<120 {
                    try? await Task.sleep(nanoseconds: intervalNs)
                    guard !Task.isCancelled else { return }
                    let st = (try? await NuvioSyncService.shared.pollQRLogin(qr: qr)) ?? "pending"
                    if st == "approved" {
                        nuvioQRStatus = "Autorisation reçue ! Connexion en cours..."
                        let sess = try await NuvioSyncService.shared.exchangeQRLogin(qr: qr)
                        guard !Task.isCancelled else { return }
                        prepareAccountSwitchIfNeeded(newEmail: sess.email)
                        nuvioEmail = sess.email
                        nuvioQRSession = nil
                        nuvioQRStatus = ""
                        nuvioSyncStatus = "Connecté par QR code (\(sess.email)) ! Import des profils..."
                        await syncWithNuvio(pullProfiles: true)
                        if activeProfile != nil {
                            showProfilePicker = false
                            await refreshHome()
                        }
                        return
                    } else if st == "expired" || st == "denied" || st == "cancelled" {
                        nuvioQRSession = nil
                        nuvioQRStatus = "Code expiré ou refusé. Générez un nouveau QR code."
                        return
                    }
                }
                nuvioQRSession = nil
                nuvioQRStatus = "Délai dépassé. Cliquez sur Générer un QR code pour réessayer."
            } catch {
                if !Task.isCancelled {
                    nuvioQRSession = nil
                    nuvioQRStatus = "Erreur QR code : \(error.localizedDescription)"
                }
            }
        }
    }

    func syncWithNuvio(pullProfiles: Bool = false) async {
        guard nuvioEmail != nil else { return }
        isSyncingNuvio = true
        defer { isSyncingNuvio = false }

        do {
            if pullProfiles {
                let imported = try await NuvioSyncService.shared.pullProfilesWithAddons()
                if !imported.isEmpty {
                    let palette = ["#B91C1C", "#1D4ED8", "#15803D", "#B45309", "#7E22CE", "#334155"]

                    for (rp, manifestURL, extraURLs) in imported {
                        let cleanName = rp.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let displayName = cleanName.isEmpty
                            ? (rp.profileIndex == 1 ? "Profil principal" : "Profil \(rp.profileIndex)")
                            : cleanName
                        let fallbackColor = palette[max(0, rp.profileIndex - 1) % palette.count]
                        let colorHex = (rp.avatarColorHex?.isEmpty == false) ? rp.avatarColorHex! : fallbackColor

                        // 1) Correspondance stricte par index Nuvio (#1, #2, #3...) :
                        // ne jamais écraser un autre profil Nuvio même s'ils partagent la même URL AIOStreams !
                        let savedNamesMap = UserDefaults.standard.dictionary(forKey: "pf_custom_names_map_v1") as? [String: String] ?? [:]
                        if let idx = profiles.firstIndex(where: { $0.nuvioProfileIndex == rp.profileIndex }) {
                            let customLocal = savedNamesMap["nuvio_\(rp.profileIndex)"] ?? savedNamesMap[profiles[idx].id.uuidString]
                            profiles[idx].name = (customLocal?.isEmpty == false) ? customLocal! : displayName
                            profiles[idx].manifestURL = manifestURL
                            profiles[idx].extraManifestURLs = extraURLs
                            if (profiles[idx].colorHex?.isEmpty ?? true), let c = rp.avatarColorHex, !c.isEmpty { profiles[idx].colorHex = c }
                            if profiles[idx].avatarImageBase64 == nil && (profiles[idx].avatarImageUrl?.isEmpty ?? true),
                               let rUrl = rp.avatarUrl, !rUrl.isEmpty {
                                profiles[idx].avatarImageUrl = rUrl
                            }
                        }
                        // 2) Rattachement d'un ancien profil local sans index Nuvio ayant exactement le même nom
                        else if !cleanName.isEmpty,
                                let idx = profiles.firstIndex(where: {
                                    $0.nuvioProfileIndex == nil && $0.name.caseInsensitiveCompare(cleanName) == .orderedSame
                                }) {
                            let customLocal = savedNamesMap["nuvio_\(rp.profileIndex)"] ?? savedNamesMap[profiles[idx].id.uuidString]
                            profiles[idx].name = (customLocal?.isEmpty == false) ? customLocal! : displayName
                            profiles[idx].manifestURL = manifestURL
                            profiles[idx].extraManifestURLs = extraURLs
                            if (profiles[idx].colorHex?.isEmpty ?? true), let c = rp.avatarColorHex, !c.isEmpty { profiles[idx].colorHex = c }
                            if profiles[idx].avatarImageBase64 == nil && (profiles[idx].avatarImageUrl?.isEmpty ?? true),
                               let rUrl = rp.avatarUrl, !rUrl.isEmpty {
                                profiles[idx].avatarImageUrl = rUrl
                            }
                            profiles[idx].nuvioProfileIndex = rp.profileIndex
                        }
                        // 3) Création d'un profil Nuvio distinct (ex. restauration du profil #1 en tête)
                        else {
                            let savedTvMap = UserDefaults.standard.dictionary(forKey: tvModeMapKey) as? [String: Bool] ?? [:]
                            let savedKidsMap = UserDefaults.standard.dictionary(forKey: kidsModeMapKey) as? [String: Bool] ?? [:]
                            let savedAvatars = UserDefaults.standard.dictionary(forKey: profileAvatarsMapKey) as? [String: String] ?? [:]
                            let savedAvatarUrls = UserDefaults.standard.dictionary(forKey: profileAvatarUrlsMapKey) as? [String: String] ?? [:]
                            let savedTmdbKeys = UserDefaults.standard.dictionary(forKey: profileTmdbKeysMapKey) as? [String: String] ?? [:]
                            let b64 = savedAvatars["nuvio_\(rp.profileIndex)"]
                            let fallbackUrl = savedAvatarUrls["nuvio_\(rp.profileIndex)"] ?? ((b64?.isEmpty ?? true) ? rp.avatarUrl : nil)
                            let customLocal = savedNamesMap["nuvio_\(rp.profileIndex)"]
                            profiles.append(AddonProfile(
                                name: (customLocal?.isEmpty == false) ? customLocal! : displayName,
                                manifestURL: manifestURL,
                                colorHex: colorHex,
                                tmdbApiKey: savedTmdbKeys["nuvio_\(rp.profileIndex)"],
                                nuvioProfileIndex: rp.profileIndex,
                                isTvMode: savedTvMap["nuvio_\(rp.profileIndex)"],
                                isKidsMode: savedKidsMap["nuvio_\(rp.profileIndex)"],
                                extraManifestURLs: extraURLs,
                                avatarImageBase64: b64,
                                avatarImageUrl: fallbackUrl
                            ))
                        }
                    }

                    // Toujours ordonner les profils Nuvio par index croissant (#1 en premier, puis #2, #3...)
                    profiles.sort { ($0.nuvioProfileIndex ?? 999) < ($1.nuvioProfileIndex ?? 999) }

                    // Préserver STRICTEMENT le dernier profil actif (y compris profil #2, #3 ou profils personnalisés #4+)
                    if activeProfileId == nil || !profiles.contains(where: { $0.id == activeProfileId }) {
                        let newActiveId = profiles.first(where: { $0.nuvioProfileIndex == 1 })?.id ?? profiles.first?.id
                        if newActiveId != activeProfileId {
                            activeProfileId = newActiveId
                            loadProfileScopedData(for: newActiveId)
                        }
                    }
                    // Purger les anciennes clés globales non isolées pour éviter tout mélange entre profils
                    UserDefaults.standard.removeObject(forKey: historyKey)
                    UserDefaults.standard.removeObject(forKey: favsKey)
                    persist()
                }
            }

            // Synchronisation cloud complète de TOUS les profils (Mode TV, Mode Enfant, profils supplémentaires, réglages, avatar...)
            await syncAllProfileConfigsWithNuvio()

            let targetProfileId = activeProfile?.id
            // Ne synchroniser l'historique & Ma liste Nuvio que pour les profils Nuvio (#1..#3) :
            // les profils personnalisés supplémentaires (#4, #5, Enfant, Invité...) gardent un historique 100 % isolé !
            guard let profIdx = activeProfile?.nuvioProfileIndex else {
                let fmt = DateFormatter()
                fmt.timeStyle = .short
                nuvioSyncStatus = "Synchronisé avec Nuvio (\(profiles.count) profil(s) • \(fmt.string(from: Date())))"
                return
            }

            // 0) Récupérer automatiquement la clé API TMDB pour CE profil uniquement + clés Trakt/Simkl
            if effectiveTmdbApiKey == nil,
               let remoteKey = await NuvioSyncService.shared.pullTMDBApiKey(profileIndex: profIdx),
               !remoteKey.isEmpty,
               activeProfile?.id == targetProfileId {
                saveActiveProfileTmdbApiKey(remoteKey, pushCloud: false)
            }
            let remoteCreds = await NuvioSyncService.shared.pullTrackerCredentials(profileIndex: profIdx)
            if traktClientId.isEmpty, let tid = remoteCreds.traktClientId, !tid.isEmpty {
                saveTrackerCredentials(traktId: tid, pushToNuvio: false)
            }
            if traktClientSecret.isEmpty, let tsec = remoteCreds.traktClientSecret, !tsec.isEmpty {
                saveTrackerCredentials(traktSecret: tsec, pushToNuvio: false)
            }
            if simklClientId.isEmpty, let sid = remoteCreds.simklClientId, !sid.isEmpty {
                saveTrackerCredentials(simklId: sid, pushToNuvio: false)
            }

            // 1) Synchronisation stricte « Ma liste » (Library) — autoritaire pour CE profil uniquement (p_profile_id = profIdx)
            if let remoteLib = try? await NuvioSyncService.shared.pullLibrary(profileIndex: profIdx) {
                guard activeProfile?.id == targetProfileId else { return }
                let localFavMap = Dictionary(favorites.map { ($0.uniqueKey, $0) }, uniquingKeysWith: { first, _ in first })
                var freshFavs: [MetaPreview] = []
                var seenFavKeys = Set<String>()
                for item in remoteLib {
                    let key = "\(item.contentType):\(item.contentId)"
                    guard seenFavKeys.insert(key).inserted else { continue }
                    let remotePreview = MetaPreview(
                        id: item.contentId,
                        type: item.contentType,
                        name: item.name.isEmpty ? item.contentId : item.name,
                        poster: item.poster,
                        background: item.background,
                        description: item.description,
                        releaseInfo: item.releaseInfo,
                        imdbRating: item.imdbRating.map { String(format: "%.1f", $0) },
                        genres: item.genres
                    )
                    if remotePreview.needsMetadataRepair, let cached = localFavMap[key], !cached.needsMetadataRepair {
                        freshFavs.append(cached)
                    } else {
                        freshFavs.append(remotePreview)
                    }
                }
                favorites = freshFavs
            }

            // 2) Synchronisation stricte « Reprendre la lecture » (WatchProgress) — autoritaire pour CE profil uniquement !
            // Remplace entièrement les éventuelles entrées d'un autre profil qui auraient fui avant l'isolation stricte.
            if let remoteProgress = try? await NuvioSyncService.shared.pullWatchProgress(profileIndex: profIdx) {
                guard activeProfile?.id == targetProfileId else { return }
                let localMap = Dictionary(watchHistory.map { ("\($0.item.type):\(Self.canonicalBaseId($0.item.id))", $0) }, uniquingKeysWith: { first, _ in first })
                let catalogPool = homeRows.flatMap(\.items) + heroSlides.map(\.item) + favorites
                let catalogByKey = Dictionary(catalogPool.map { ("\($0.type):\(Self.canonicalBaseId($0.id))", $0) }, uniquingKeysWith: { first, _ in first })

                // Garder uniquement l'épisode/avancement le plus récent par contenu (film ou série) pour CE profil
                // + synchroniser l'état « Déjà vu » (épisodes, saisons, séries, films) et les suppressions depuis Nuvio !
                var latestByContentKey: [String: NuvioWatchProgressRecord] = [:]
                var clearedOrFinishedTsByBase: [String: Int64] = [:]
                for rec in remoteProgress {
                    let posSec = Double(rec.position) / 1000.0
                    let durSec = Double(rec.duration) / 1000.0
                    let baseCid = Self.canonicalBaseId(rec.contentId)
                    if durSec > 30, (posSec / durSec) >= 0.90 {
                        let wk = (rec.season != nil && rec.episode != nil) ? "\(baseCid):\(rec.season!):\(rec.episode!)" : "\(baseCid):0:0"
                        watchedEpisodeKeys.insert(wk)
                        if rec.lastWatched > (clearedOrFinishedTsByBase[baseCid] ?? 0) {
                            clearedOrFinishedTsByBase[baseCid] = rec.lastWatched
                        }
                        continue
                    }
                    if posSec == 0, durSec > 0 {
                        if durSec >= 1000 {
                            let wk = (rec.season != nil && rec.episode != nil) ? "\(baseCid):\(rec.season!):\(rec.episode!)" : "\(baseCid):0:0"
                            watchedEpisodeKeys.remove(wk)
                        }
                        if rec.lastWatched > (clearedOrFinishedTsByBase[baseCid] ?? 0) {
                            clearedOrFinishedTsByBase[baseCid] = rec.lastWatched
                        }
                        continue
                    }
                    guard posSec >= 1, durSec > 30 else { continue }
                    let frac = posSec / durSec
                    guard frac < 0.95 else { continue }

                    let key = "\(rec.contentType):\(baseCid)"
                    if let prev = latestByContentKey[key], prev.lastWatched >= rec.lastWatched {
                        continue
                    }
                    latestByContentKey[key] = rec
                }

                // Eviction des anciens enregistrements terminés ou supprimés plus récemment sur un autre appareil
                for (k, rec) in latestByContentKey {
                    let baseCid = Self.canonicalBaseId(rec.contentId)
                    if let clearedTs = clearedOrFinishedTsByBase[baseCid], rec.lastWatched + 1500 < clearedTs {
                        latestByContentKey.removeValue(forKey: k)
                    }
                }

                struct PendingRec {
                    let rec: NuvioWatchProgressRecord
                    let key: String
                    let posSec: Double
                    let durSec: Double
                    let remoteDate: Date
                    let epId: String?
                    let epTitle: String?
                    let knownGoodPreview: MetaPreview?
                }

                var pending: [PendingRec] = []
                var toResolve: [String: (type: String, id: String)] = [:]

                for (key, rec) in latestByContentKey {
                    let posSec = Double(rec.position) / 1000.0
                    let durSec = Double(rec.duration) / 1000.0
                    let remoteDate = Date(timeIntervalSince1970: Double(rec.lastWatched) / 1000.0)

                    let epId: String?
                    let epTitle: String?
                    if rec.contentType == "series" || rec.season != nil || rec.episode != nil {
                        if let s = rec.season, let e = rec.episode {
                            epId = rec.videoId.contains(":") ? rec.videoId : "\(rec.contentId):\(s):\(e)"
                            epTitle = String(format: "S%02dE%02d", s, e)
                        } else {
                            epId = rec.videoId
                            epTitle = nil
                        }
                    } else {
                        epId = nil
                        epTitle = nil
                    }

                    let localCandidate = localMap[key]?.item
                    let catalogCandidate = catalogByKey[key]
                    let goodPreview: MetaPreview? = {
                        if let c = localCandidate, !c.needsMetadataRepair { return c }
                        if let c = catalogCandidate, !c.needsMetadataRepair { return c }
                        return nil
                    }()

                    if goodPreview == nil {
                        toResolve[key] = (rec.contentType, rec.contentId)
                    }

                    pending.append(PendingRec(
                        rec: rec,
                        key: key,
                        posSec: posSec,
                        durSec: durSec,
                        remoteDate: remoteDate,
                        epId: epId,
                        epTitle: epTitle,
                        knownGoodPreview: goodPreview
                    ))
                }

                // Résolution parallèle ultra-rapide (TMDB FR -> AIOStreams -> tmdb.elfhosted.com -> Cinemeta)
                let base = activeBaseURL
                let apiKey = effectiveTmdbApiKey
                let resolvedPreviews: [String: MetaPreview] = await withTaskGroup(of: (String, MetaPreview?).self) { group in
                    for (k, info) in toResolve {
                        group.addTask {
                            let meta = await StremioClient.shared.resolveMetaPreview(
                                base: base,
                                type: info.type,
                                id: info.id,
                                apiKey: apiKey
                            )
                            return (k, meta)
                        }
                    }
                    var map: [String: MetaPreview] = [:]
                    for await (k, meta) in group {
                        if let meta { map[k] = meta }
                    }
                    return map
                }

                guard activeProfile?.id == targetProfileId else { return }

                // Liste strictement construite à partir des données Nuvio de CE profil uniquement !
                var freshHistory: [WatchProgress] = []
                for item in pending {
                    let finalPreview = item.knownGoodPreview
                        ?? resolvedPreviews[item.key]
                        ?? localMap[item.key]?.item
                        ?? MetaPreview(
                            id: item.rec.contentId,
                            type: item.rec.contentType,
                            name: item.rec.contentId,
                            poster: nil,
                            background: nil,
                            description: nil,
                            releaseInfo: nil,
                            imdbRating: nil,
                            genres: nil
                        )

                    let isQueuedNext = (item.epId != nil && item.posSec >= 1 && item.posSec < 15)
                    freshHistory.append(WatchProgress(
                        item: finalPreview,
                        episodeId: item.epId,
                        episodeTitle: item.epTitle,
                        positionSeconds: item.posSec,
                        durationSeconds: item.durSec,
                        updatedAt: item.remoteDate,
                        isUpNext: isQueuedNext
                    ))
                }

                // Fusion intelligente : ne JAMAIS écraser une reprise locale plus récente avec un état Nuvio en retard,
                // mais évincer immédiatement tout titre terminé ou supprimé plus récemment sur un autre appareil (Web / Android / iPhone) !
                let keptLocal = watchHistory.filter { h in
                    let baseCid = Self.canonicalBaseId(h.item.id)
                    if let clearedTs = clearedOrFinishedTsByBase[baseCid] {
                        let localMs = Int64(h.updatedAt.timeIntervalSince1970 * 1000.0)
                        if clearedTs > localMs + 1500 { return false }
                    }
                    return (h.isUpNext ?? false) || (h.positionSeconds >= 5 && h.durationSeconds > 30 && h.progressFraction < 0.90)
                }
                watchHistory = Array(Self.deduplicateWatchHistory(freshHistory + keptLocal).prefix(25))
            }

            guard activeProfile?.id == targetProfileId else { return }

            // Réparer automatiquement les éventuelles fiches locales encore en `tmdb:...` ou sans affiche, puis dédupliquer
            await repairWatchHistoryMetadata(force: false)
            watchHistory = Array(Self.deduplicateWatchHistory(watchHistory).prefix(25))

            persist()
            syncTopShelfCache()
            if releaseNotificationsEnabled && !activeProfileIsTvMode {
                Task { await self.refreshCalendar(force: true) }
            }
            let fmt = DateFormatter()
            fmt.timeStyle = .short
            nuvioSyncStatus = "Synchronisé avec Nuvio (\(profiles.count) profil(s) • \(fmt.string(from: Date())))"
        } catch {
            nuvioSyncStatus = "Synchro Nuvio : \(error.localizedDescription)"
        }
    }

    // MARK: - Synchronisation Cloud complète par profil (Mode TV + réglages + clé TMDB + avatar + favoris TV)

    private var profileConfigPushTasks: [Int: Task<Void, Never>] = [:]

    private func profileConfigTimestampKey(for profile: AddonProfile) -> String {
        if let idx = profile.nuvioProfileIndex { return "pf_cfg_ts_nuvio_\(idx)" }
        return "pf_cfg_ts_\(profile.id.uuidString)"
    }

    private func getProfileConfigUpdatedAt(for profile: AddonProfile) -> Int64 {
        let v = UserDefaults.standard.object(forKey: profileConfigTimestampKey(for: profile)) as? NSNumber
        return v?.int64Value ?? 0
    }

    private func setProfileConfigUpdatedAt(for profile: AddonProfile, ts: Int64) {
        UserDefaults.standard.set(NSNumber(value: ts), forKey: profileConfigTimestampKey(for: profile))
        UserDefaults.standard.set(NSNumber(value: ts), forKey: "pf_cfg_ts_\(profile.id.uuidString)")
        if let idx = profile.nuvioProfileIndex {
            UserDefaults.standard.set(NSNumber(value: ts), forKey: "pf_cfg_ts_nuvio_\(idx)")
        }
    }

    private func getProfileTvModeUpdatedAt(for profile: AddonProfile) -> Int64 {
        let a = (UserDefaults.standard.object(forKey: "pf_tv_mode_ts_\(profile.id.uuidString)") as? NSNumber)?.int64Value ?? 0
        let b = profile.nuvioProfileIndex.flatMap { (UserDefaults.standard.object(forKey: "pf_tv_mode_ts_nuvio_\($0)") as? NSNumber)?.int64Value } ?? 0
        return max(a, b)
    }

    private func setProfileTvModeUpdatedAt(for profile: AddonProfile, ts: Int64) {
        UserDefaults.standard.set(NSNumber(value: ts), forKey: "pf_tv_mode_ts_\(profile.id.uuidString)")
        if let idx = profile.nuvioProfileIndex {
            UserDefaults.standard.set(NSNumber(value: ts), forKey: "pf_tv_mode_ts_nuvio_\(idx)")
        }
    }

    private func getProfileKidsModeUpdatedAt(for profile: AddonProfile) -> Int64 {
        let a = (UserDefaults.standard.object(forKey: "pf_kids_mode_ts_\(profile.id.uuidString)") as? NSNumber)?.int64Value ?? 0
        let b = profile.nuvioProfileIndex.flatMap { (UserDefaults.standard.object(forKey: "pf_kids_mode_ts_nuvio_\($0)") as? NSNumber)?.int64Value } ?? 0
        return max(a, b)
    }

    private func setProfileKidsModeUpdatedAt(for profile: AddonProfile, ts: Int64) {
        UserDefaults.standard.set(NSNumber(value: ts), forKey: "pf_kids_mode_ts_\(profile.id.uuidString)")
        if let idx = profile.nuvioProfileIndex {
            UserDefaults.standard.set(NSNumber(value: ts), forKey: "pf_kids_mode_ts_nuvio_\(idx)")
        }
    }

    private func buildProfileConfigDict(for profile: AddonProfile, updatedAtMs: Int64) -> [String: Any] {
        let isActive = (activeProfileId == profile.id)
        var sDict: [String: Any] = [:]
        if isActive {
            sDict = [
                "appTheme": appTheme == "pinceflix" ? "pinceflix" : "pirateflix",
                "playIntroOnLaunch": playIntroOnLaunch,
                "introSoundMode": introSoundMode.rawValue,
                "autoPlayFirstStream": autoPlayFirstStream,
                "autoPlayNextEpisode": autoPlayNextEpisode,
                "autoPlayShortEpisodes": autoPlayShortEpisodes,
                "playbackLanguageMode": playbackLanguageMode.rawValue,
                "autoReadSubtitles": autoReadSubtitles,
                "cinechatAutoVoice": cinechatAutoVoice,
                "subtitleReadMode": subtitleReadMode.rawValue,
                "subtitleSpeechRate": subtitleSpeechRate,
                "neuralTtsVoice": neuralTtsVoice,
                "neuralTtsVolume": neuralTtsVolume,
                "neuralTtsRate": neuralTtsRate,
                "subtitleFontScale": subtitleFontScale,
                "subtitleTextOpacity": subtitleTextOpacity,
                "subtitleBackgroundOpacity": subtitleBackgroundOpacity,
                "adaptToScreen": adaptToScreen,
                "hideIncompatibleQuality": hideIncompatibleQuality,
                "maxQualityPref": maxQualityPref,
                "holdSpeedRate": holdSpeedRate,
                "seekPreviewEnabled": seekPreviewEnabled,
                "screensaverDelaySeconds": screensaverDelaySeconds,
                "posterCardSize": posterCardSize.rawValue,
                "audioDelayMs": audioDelayMs,
                "headphoneAudioMode": headphoneAudioMode.rawValue,
                "releaseNotificationsEnabled": releaseNotificationsEnabled
            ]
        } else {
            for sk in profileSettingsKeys(for: profile) {
                if let d = UserDefaults.standard.dictionary(forKey: sk), !d.isEmpty {
                    sDict = d
                    break
                }
            }
        }

        var tlDict: [String: String] = [:]
        for sk in profileTitleLangKeys(for: profile) {
            if let d = UserDefaults.standard.dictionary(forKey: sk) as? [String: String], !d.isEmpty {
                tlDict = d
                break
            }
        }
        var adDict: [String: Bool] = [:]
        for sk in profileTitleAdKeys(for: profile) {
            if let d = UserDefaults.standard.dictionary(forKey: sk) as? [String: Bool], !d.isEmpty {
                adDict = d
                break
            }
        }

        let tk = tvScopeKey(for: profile)
        let tvFavList: [TvChannelItem]
        if isActive {
            tvFavList = tvFavorites
        } else if let data = UserDefaults.standard.data(forKey: tvFavsPrefix + tk),
                  let decoded = try? JSONDecoder().decode([TvChannelItem].self, from: data) {
            tvFavList = decoded
        } else {
            tvFavList = []
        }
        let tvFavArr: [[String: Any]] = tvFavList.prefix(60).map { ch in
            [
                "id": ch.id,
                "type": ch.type,
                "name": ch.name,
                "logo": ch.logo ?? "",
                "group": ch.category,
                "sourceBaseUrl": ch.sourceBaseUrl
            ]
        }

        let searches = isActive
            ? recentSearches
            : (UserDefaults.standard.stringArray(forKey: scopedSearchesKey(for: profile.id)) ?? [])

        let b64: String
        if let rawB64 = profile.avatarImageBase64, rawB64.count <= 320_000 {
            b64 = rawB64
        } else {
            b64 = ""
        }
        let avatarMeta = getProfileAvatarMeta(for: profile)

        let profRatings: [String: RatedContentEntry]
        if isActive {
            profRatings = contentRatings
        } else if let data = UserDefaults.standard.data(forKey: scopedRatingsKey(for: profile.id)),
                  let decoded = try? JSONDecoder().decode([String: RatedContentEntry].self, from: data) {
            profRatings = decoded
        } else {
            profRatings = [:]
        }
        let ratingsArr: [[String: Any]] = profRatings.values
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(120)
            .map { r in
                [
                    "key": r.key,
                    "id": r.itemId,
                    "type": r.type,
                    "name": r.name,
                    "genres": r.genres,
                    "rating": r.rating.rawValue,
                    "ts": NSNumber(value: Int64(r.updatedAt.timeIntervalSince1970 * 1000.0))
                ]
            }

        let tvTs = getProfileTvModeUpdatedAt(for: profile)
        let kidsTs = getProfileKidsModeUpdatedAt(for: profile)
        var payload: [String: Any] = [
            "version": 1,
            "updatedAtMs": NSNumber(value: updatedAtMs),
            "isTvMode": isProfileTvMode(profile),
            "tvModeUpdatedAtMs": NSNumber(value: tvTs > 0 ? tvTs : updatedAtMs),
            "isKidsMode": isProfileKidsMode(profile),
            "kidsModeUpdatedAtMs": NSNumber(value: kidsTs > 0 ? kidsTs : updatedAtMs),
            "appTheme": (sDict["appTheme"] as? String) == "pinceflix" ? "pinceflix" : "pirateflix",
            "playIntro": (sDict["playIntroOnLaunch"] as? Bool) ?? true,
            "introSound": (sDict["introSoundMode"] as? String) ?? "custom",
            "autoPlayFirst": (sDict["autoPlayFirstStream"] as? Bool) ?? true,
            "autoPlayNextEpisode": (sDict["autoPlayNextEpisode"] as? Bool) ?? false,
            "autoPlayShortEpisodes": (sDict["autoPlayShortEpisodes"] as? Bool) ?? true,
            "langMode": (sDict["playbackLanguageMode"] as? String) ?? "vf",
            "headphoneAudioMode": (sDict["headphoneAudioMode"] as? String) ?? "auto",
            "audioDelayMs": (sDict["audioDelayMs"] as? NSNumber)?.intValue ?? 0,
            "autoReadSubtitles": (sDict["autoReadSubtitles"] as? Bool) ?? false,
            "cinechatAutoVoice": (sDict["cinechatAutoVoice"] as? Bool) ?? true,
            "subtitleReadMode": (sDict["subtitleReadMode"] as? String) ?? SubtitleReadMode.neural.rawValue,
            "subtitleSpeechRate": (sDict["subtitleSpeechRate"] as? NSNumber)?.doubleValue ?? 0.54,
            "neuralTtsVoice": (sDict["neuralTtsVoice"] as? String) ?? "fr-FR-HenriNeural",
            "neuralTtsVolume": (sDict["neuralTtsVolume"] as? NSNumber)?.doubleValue ?? 0.65,
            "neuralTtsRate": (sDict["neuralTtsRate"] as? NSNumber)?.doubleValue ?? 1.0,
            "subtitleFontScale": (sDict["subtitleFontScale"] as? NSNumber)?.doubleValue ?? 1.0,
            "subtitleTextOpacity": (sDict["subtitleTextOpacity"] as? NSNumber)?.doubleValue ?? 1.0,
            "subtitleBgOpacity": (sDict["subtitleBackgroundOpacity"] as? NSNumber)?.doubleValue ?? 0.0,
            "adaptToScreen": (sDict["adaptToScreen"] as? Bool) ?? true,
            "hideIncompatibleQuality": (sDict["hideIncompatibleQuality"] as? Bool) ?? true,
            "maxQualityPref": (sDict["maxQualityPref"] as? String) ?? "auto",
            "holdSpeedRate": (sDict["holdSpeedRate"] as? NSNumber)?.doubleValue ?? 2.0,
            "seekPreviewEnabled": (sDict["seekPreviewEnabled"] as? Bool) ?? true,
            "screensaverDelaySeconds": (sDict["screensaverDelaySeconds"] as? NSNumber)?.intValue ?? 300,
            "posterCardSize": (sDict["posterCardSize"] as? String) ?? PosterCardSize.standard.rawValue,
            "releaseNotifications": (sDict["releaseNotificationsEnabled"] as? Bool) ?? false,
            "tmdbApiKey": profile.tmdbApiKey ?? "",
            "customDisplayName": profile.name,
            "avatarColorHex": profile.colorHex ?? "",
            "avatarImageUrl": profile.avatarImageUrl ?? "",
            "avatarImageBase64": b64,
            "avatarDeleted": avatarMeta.deleted && b64.isEmpty && (profile.avatarImageUrl?.isEmpty ?? true),
            "avatarUpdatedAtMs": NSNumber(value: avatarMeta.ts),
            "titleLangPrefs": tlDict,
            "titleAdPrefs": adDict,
            "tvFavorites": tvFavArr,
            "searchHistory": Array(searches.prefix(10)),
            "contentRatings": ratingsArr
        ]
        if profile.nuvioProfileIndex == 1 {
            let extraArr: [[String: Any]] = profiles.filter { $0.nuvioProfileIndex == nil }.prefix(12).map { ep in
                [
                    "id": ep.id.uuidString,
                    "name": ep.name,
                    "manifestUrl": ep.manifestURL,
                    "extraManifestUrls": ep.extraManifestURLs ?? [],
                    "colorHex": ep.colorHex ?? "#1D4ED8",
                    "tmdbApiKey": ep.tmdbApiKey ?? "",
                    "isTvMode": isProfileTvMode(ep),
                    "isKidsMode": isProfileKidsMode(ep),
                    "avatarImageUrl": ep.avatarImageUrl ?? "",
                    "avatarImageBase64": (ep.avatarImageBase64?.count ?? 0) <= 160_000 ? (ep.avatarImageBase64 ?? "") : ""
                ]
            }
            payload["extraProfiles"] = extraArr
            payload["deletedExtraProfileIds"] = Array(getDeletedExtraProfileIds())
        }
        return payload
    }

    private func getProfileAvatarMeta(for profile: AddonProfile) -> (deleted: Bool, ts: Int64) {
        let del: Bool
        let ts: Int64
        if let idx = profile.nuvioProfileIndex, UserDefaults.standard.object(forKey: "pf_avatar_del_nuvio_\(idx)") != nil {
            del = UserDefaults.standard.bool(forKey: "pf_avatar_del_nuvio_\(idx)")
            ts = (UserDefaults.standard.object(forKey: "pf_avatar_ts_nuvio_\(idx)") as? NSNumber)?.int64Value ?? 0
        } else {
            del = UserDefaults.standard.bool(forKey: "pf_avatar_del_\(profile.id.uuidString)")
            ts = (UserDefaults.standard.object(forKey: "pf_avatar_ts_\(profile.id.uuidString)") as? NSNumber)?.int64Value ?? 0
        }
        return (del, ts)
    }

    private func setProfileAvatarMeta(for profile: AddonProfile, deleted: Bool, ts: Int64) {
        UserDefaults.standard.set(deleted, forKey: "pf_avatar_del_\(profile.id.uuidString)")
        UserDefaults.standard.set(NSNumber(value: ts), forKey: "pf_avatar_ts_\(profile.id.uuidString)")
        if let idx = profile.nuvioProfileIndex {
            UserDefaults.standard.set(deleted, forKey: "pf_avatar_del_nuvio_\(idx)")
            UserDefaults.standard.set(NSNumber(value: ts), forKey: "pf_avatar_ts_nuvio_\(idx)")
        }
    }

    private func schedulePushProfileConfig(for profile: AddonProfile, immediate: Bool = false) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        setProfileConfigUpdatedAt(for: profile, ts: nowMs)
        guard nuvioEmail != nil else { return }
        guard let profIdx = profile.nuvioProfileIndex else {
            pushPrimaryExtraProfilesSync()
            return
        }
        let snapshot = buildProfileConfigDict(for: profile, updatedAtMs: nowMs)
        profileConfigPushTasks[profIdx]?.cancel()
        profileConfigPushTasks[profIdx] = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 700_000_000)
                if Task.isCancelled { return }
            }
            _ = await NuvioSyncService.shared.pushPirateFlixProfileConfig(profileIndex: profIdx, config: snapshot)
        }
    }

    @discardableResult
    private func applyRemoteProfileConfig(for profile: AddonProfile, cfg: [String: Any]) -> Bool {
        let remoteTs = (cfg["updatedAtMs"] as? NSNumber)?.int64Value ?? Int64(Date().timeIntervalSince1970 * 1000.0)
        let isActive = (activeProfileId == profile.id)
        let prevTv = isProfileTvMode(profile)
        let hasRemoteTv = (cfg["isTvMode"] as? Bool) != nil
        let remoteTvRaw = (cfg["isTvMode"] as? Bool) ?? prevTv
        let remoteTvTs = (cfg["tvModeUpdatedAtMs"] as? NSNumber)?.int64Value ?? remoteTs
        let localTvTs = getProfileTvModeUpdatedAt(for: profile)
        let remoteTv = (hasRemoteTv && (remoteTvTs >= localTvTs || localTvTs == 0)) ? remoteTvRaw : prevTv

        let prevKids = isProfileKidsMode(profile)
        let hasRemoteKids = (cfg["isKidsMode"] as? Bool) != nil
        let remoteKidsRaw = (cfg["isKidsMode"] as? Bool) ?? prevKids
        let remoteKidsTs = (cfg["kidsModeUpdatedAtMs"] as? NSNumber)?.int64Value ?? remoteTs
        let localKidsTs = getProfileKidsModeUpdatedAt(for: profile)
        let remoteKids = remoteTv ? false : ((hasRemoteKids && (remoteKidsTs >= localKidsTs || localKidsTs == 0)) ? remoteKidsRaw : prevKids)

        var needsBackfillPush = false
        if localTvTs > remoteTvTs && prevTv != remoteTvRaw { needsBackfillPush = true }
        if localKidsTs > remoteKidsTs && prevKids != remoteKidsRaw { needsBackfillPush = true }

        var tvMap = UserDefaults.standard.dictionary(forKey: tvModeMapKey) as? [String: Bool] ?? [:]
        tvMap[profile.id.uuidString] = remoteTv
        if let idx = profile.nuvioProfileIndex { tvMap["nuvio_\(idx)"] = remoteTv }
        UserDefaults.standard.set(tvMap, forKey: tvModeMapKey)
        setProfileTvModeUpdatedAt(for: profile, ts: max(localTvTs, remoteTvTs))

        var kidsMap = UserDefaults.standard.dictionary(forKey: kidsModeMapKey) as? [String: Bool] ?? [:]
        kidsMap[profile.id.uuidString] = remoteKids
        if let idx = profile.nuvioProfileIndex { kidsMap["nuvio_\(idx)"] = remoteKids }
        setProfileKidsModeUpdatedAt(for: profile, ts: max(localKidsTs, remoteKidsTs))
        UserDefaults.standard.set(kidsMap, forKey: kidsModeMapKey)

        let sDict: [String: Any] = [
            "appTheme": (cfg["appTheme"] as? String) == "pinceflix" ? "pinceflix" : "pirateflix",
            "playIntroOnLaunch": (cfg["playIntro"] as? Bool) ?? true,
            "introSoundMode": (cfg["introSound"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "custom",
            "autoPlayFirstStream": (cfg["autoPlayFirst"] as? Bool) ?? true,
            "autoPlayNextEpisode": (cfg["autoPlayNextEpisode"] as? Bool) ?? false,
            "autoPlayShortEpisodes": (cfg["autoPlayShortEpisodes"] as? Bool) ?? true,
            "playbackLanguageMode": (cfg["langMode"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "vf",
            "autoReadSubtitles": (cfg["autoReadSubtitles"] as? Bool) ?? false,
            "cinechatAutoVoice": (cfg["cinechatAutoVoice"] as? Bool) ?? true,
            "subtitleReadMode": (cfg["subtitleReadMode"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? SubtitleReadMode.neural.rawValue,
            "subtitleSpeechRate": (cfg["subtitleSpeechRate"] as? NSNumber)?.floatValue ?? 0.54,
            "neuralTtsVoice": (cfg["neuralTtsVoice"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "fr-FR-HenriNeural",
            "neuralTtsVolume": min(max((cfg["neuralTtsVolume"] as? NSNumber)?.floatValue ?? 0.65, 0.10), 1.50),
            "neuralTtsRate": min(max((cfg["neuralTtsRate"] as? NSNumber)?.floatValue ?? 1.0, 0.75), 1.50),
            "subtitleFontScale": min(max((cfg["subtitleFontScale"] as? NSNumber)?.doubleValue ?? 1.0, 0.8), 2.0),
            "subtitleTextOpacity": min(max((cfg["subtitleTextOpacity"] as? NSNumber)?.doubleValue ?? 1.0, 0.3), 1.0),
            "subtitleBackgroundOpacity": min(max((cfg["subtitleBgOpacity"] as? NSNumber)?.doubleValue ?? 0.0, 0.0), 1.0),
            "adaptToScreen": (cfg["adaptToScreen"] as? Bool) ?? true,
            "hideIncompatibleQuality": (cfg["hideIncompatibleQuality"] as? Bool) ?? true,
            "maxQualityPref": (cfg["maxQualityPref"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "auto",
            "holdSpeedRate": min(max((cfg["holdSpeedRate"] as? NSNumber)?.doubleValue ?? 2.0, 1.0), 3.0),
            "seekPreviewEnabled": (cfg["seekPreviewEnabled"] as? Bool) ?? true,
            "screensaverDelaySeconds": (cfg["screensaverDelaySeconds"] as? NSNumber)?.intValue ?? 300,
            "posterCardSize": (cfg["posterCardSize"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? PosterCardSize.standard.rawValue,
            "audioDelayMs": (cfg["audioDelayMs"] as? NSNumber)?.intValue ?? 0,
            "headphoneAudioMode": (cfg["headphoneAudioMode"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "auto",
            "releaseNotificationsEnabled": (cfg["releaseNotifications"] as? Bool) ?? false
        ]
        for sk in profileSettingsKeys(for: profile) {
            UserDefaults.standard.set(sDict, forKey: sk)
        }
        UserDefaults.standard.set((cfg["autoReadSubtitles"] as? Bool) ?? false, forKey: "pinceflix_auto_read_\(profile.id.uuidString)")

        if let tl = cfg["titleLangPrefs"] as? [String: String] {
            for sk in profileTitleLangKeys(for: profile) { UserDefaults.standard.set(tl, forKey: sk) }
        }
        if let ad = cfg["titleAdPrefs"] as? [String: Bool] {
            for sk in profileTitleAdKeys(for: profile) { UserDefaults.standard.set(ad, forKey: sk) }
        }

        let remoteTmdb: String?
        if cfg["tmdbApiKey"] != nil {
            let s = (cfg["tmdbApiKey"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            remoteTmdb = s.isEmpty ? nil : s
        } else {
            remoteTmdb = profile.tmdbApiKey
        }
        saveScopedTmdbKeyMap(for: profile, key: remoteTmdb)

        let localHasAvatar = !(profile.avatarImageBase64 ?? "").isEmpty || !(profile.avatarImageUrl ?? "").isEmpty
        let remoteUrlRaw = ((cfg["avatarImageUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
        let remoteB64Raw = ((cfg["avatarImageBase64"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
        let remoteHasAvatar = (remoteUrlRaw != nil || remoteB64Raw != nil)
        let remoteAvatarDeleted = (cfg["avatarDeleted"] as? Bool) ?? false

        let finalAvatarUrl: String?
        let finalAvatarB64: String?
        if remoteHasAvatar {
            finalAvatarUrl = remoteUrlRaw
            finalAvatarB64 = remoteB64Raw
            setProfileAvatarMeta(for: profile, deleted: false, ts: remoteTs)
        } else if remoteAvatarDeleted {
            finalAvatarUrl = nil
            finalAvatarB64 = nil
            setProfileAvatarMeta(for: profile, deleted: true, ts: remoteTs)
        } else if localHasAvatar {
            // Protection anti-écrasement : un autre appareil sans photo ne doit jamais supprimer la photo locale !
            finalAvatarUrl = profile.avatarImageUrl
            finalAvatarB64 = profile.avatarImageBase64
            needsBackfillPush = true
        } else {
            finalAvatarUrl = profile.avatarImageUrl
            finalAvatarB64 = profile.avatarImageBase64
        }
        saveCustomAvatarMap(for: profile, base64: finalAvatarB64, url: finalAvatarUrl)

        let remoteColor: String? = {
            if let c = (cfg["avatarColorHex"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), c.hasPrefix("#") {
                return c
            }
            return profile.colorHex
        }()

        if let arr = cfg["contentRatings"] as? [[String: Any]] {
            var merged: [String: RatedContentEntry]
            if isActive {
                merged = contentRatings
            } else if let data = UserDefaults.standard.data(forKey: scopedRatingsKey(for: profile.id)),
                      let decoded = try? JSONDecoder().decode([String: RatedContentEntry].self, from: data) {
                merged = decoded
            } else {
                merged = [:]
            }
            for o in arr {
                guard let key = o["key"] as? String, !key.isEmpty,
                      let rRaw = o["rating"] as? String,
                      let rating = ContentRating(rawValue: rRaw) else { continue }
                let tsMs = (o["ts"] as? NSNumber)?.doubleValue ?? 0
                let d = Date(timeIntervalSince1970: tsMs / 1000.0)
                if let existing = merged[key], existing.updatedAt > d { continue }
                let genres = (o["genres"] as? [String]) ?? []
                merged[key] = RatedContentEntry(
                    key: key,
                    itemId: (o["id"] as? String) ?? key,
                    type: (o["type"] as? String) ?? "movie",
                    name: (o["name"] as? String) ?? key,
                    genres: genres,
                    rating: rating,
                    updatedAt: d
                )
            }
            if let data = try? JSONEncoder().encode(merged) {
                UserDefaults.standard.set(data, forKey: scopedRatingsKey(for: profile.id))
            }
            if isActive { contentRatings = merged }
        }

        if let arr = cfg["tvFavorites"] as? [[String: Any]] {
            var list: [TvChannelItem] = []
            for (idxItem, o) in arr.enumerated() {
                guard let id = o["id"] as? String, !id.isEmpty else { continue }
                let type = (o["type"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "tv"
                let name = (o["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
                let logo = (o["logo"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                let group = (o["group"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Chaînes TV"
                let src = (o["sourceBaseUrl"] as? String) ?? ""
                list.append(TvChannelItem(id: id, type: type, name: name, logo: logo, category: group, genres: [group], channelNumber: idxItem + 1, sourceBaseUrl: src))
            }
            let tk = tvScopeKey(for: profile)
            if let data = try? JSONEncoder().encode(list) {
                UserDefaults.standard.set(data, forKey: tvFavsPrefix + tk)
            }
            if isActive { tvFavorites = list }
        }

        if let arr = cfg["searchHistory"] as? [String] {
            let clean = Array(arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.prefix(10))
            UserDefaults.standard.set(clean, forKey: scopedSearchesKey(for: profile.id))
            if isActive { recentSearches = clean }
        }

        setProfileConfigUpdatedAt(for: profile, ts: remoteTs)

        let remoteCustomName = (cfg["customDisplayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let rName = remoteCustomName, !rName.isEmpty {
            var nameMap = UserDefaults.standard.dictionary(forKey: "pf_custom_names_map_v1") as? [String: String] ?? [:]
            nameMap[profile.id.uuidString] = rName
            if let nIdx = profile.nuvioProfileIndex { nameMap["nuvio_\(nIdx)"] = rName }
            UserDefaults.standard.set(nameMap, forKey: "pf_custom_names_map_v1")
        }

        if let idx = profiles.firstIndex(where: { $0.id == profile.id }) {
            if let rName = remoteCustomName, !rName.isEmpty {
                profiles[idx].name = rName
            }
            profiles[idx].colorHex = remoteColor
            profiles[idx].isTvMode = remoteTv
            profiles[idx].isKidsMode = remoteKids
            profiles[idx].tmdbApiKey = remoteTmdb
            profiles[idx].avatarImageUrl = finalAvatarUrl
            profiles[idx].avatarImageBase64 = finalAvatarB64
        }
        if prevTv != remoteTv { tvModeVersion &+= 1 }
        if prevKids != remoteKids { kidsModeVersion &+= 1 }

        if isActive {
            loadProfileScopedSettings(for: profiles.first(where: { $0.id == profile.id }) ?? profile)
            if prevTv != remoteTv || prevKids != remoteKids {
                homeRows = []
                heroSlides = []
                homeHero = nil
                tvChannels = []
                tvCategories = []
                calendarEntries = []
                calendarLoadedAt = .distantPast
                Task { await refreshHome() }
            }
        }
        if profile.nuvioProfileIndex == 1 {
            var delSet = getDeletedExtraProfileIds()
            if let rDel = cfg["deletedExtraProfileIds"] as? [String] {
                for idStr in rDel where !idStr.isEmpty { delSet.insert(idStr) }
                saveDeletedExtraProfileIds(delSet)
            }
            if let remoteExtras = cfg["extraProfiles"] as? [[String: Any]] {
                var merged = profiles.filter { !($0.nuvioProfileIndex == nil && delSet.contains($0.id.uuidString)) }
                var tvM = UserDefaults.standard.dictionary(forKey: tvModeMapKey) as? [String: Bool] ?? [:]
                var kidsM = UserDefaults.standard.dictionary(forKey: kidsModeMapKey) as? [String: Bool] ?? [:]
                for eo in remoteExtras {
                    guard let eidRaw = (eo["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !eidRaw.isEmpty,
                          let ename = (eo["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !ename.isEmpty,
                          let eurl = (eo["manifestUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !eurl.isEmpty,
                          !delSet.contains(eidRaw) else { continue }
                    let uid = stableUuid(from: eidRaw)
                    if delSet.contains(uid.uuidString) { continue }
                    let exList = (eo["extraManifestUrls"] as? [String])?.filter { !$0.isEmpty }
                    let eTv = (eo["isTvMode"] as? Bool) ?? false
                    let eKids = (eo["isKidsMode"] as? Bool) ?? false
                    let eTmdb = ((eo["tmdbApiKey"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                    let eColor = ((eo["colorHex"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "#1D4ED8"
                    let eImgUrl = ((eo["avatarImageUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                    let eImgB64 = ((eo["avatarImageBase64"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                    tvM[uid.uuidString] = eTv
                    kidsM[uid.uuidString] = eKids
                    let newObj = AddonProfile(
                        id: uid, name: ename, manifestURL: eurl, colorHex: eColor, tmdbApiKey: eTmdb,
                        nuvioProfileIndex: nil, isTvMode: eTv, isKidsMode: eKids,
                        extraManifestURLs: exList, avatarImageBase64: eImgB64, avatarImageUrl: eImgUrl
                    )
                    saveScopedTmdbKeyMap(for: newObj, key: eTmdb)
                    saveCustomAvatarMap(for: newObj, base64: eImgB64, url: eImgUrl)
                    if let idxEx = merged.firstIndex(where: { $0.id == uid }) {
                        merged[idxEx] = newObj
                    } else {
                        merged.append(newObj)
                    }
                }
                UserDefaults.standard.set(tvM, forKey: tvModeMapKey)
                UserDefaults.standard.set(kidsM, forKey: kidsModeMapKey)
                profiles = merged
            }
        }
        return needsBackfillPush
    }

    private var lastQuickConfigSyncAt: Date = .distantPast

    func syncProfileConfigsQuickIfNeeded() async {
        guard nuvioEmail != nil else { return }
        if Date().timeIntervalSince(lastQuickConfigSyncAt) < 25 { return }
        lastQuickConfigSyncAt = Date()
        await syncAllProfileConfigsWithNuvio()
    }

    func syncAllProfileConfigsWithNuvio() async {
        guard nuvioEmail != nil else { return }
        let nuvioProfiles = profiles.filter { $0.nuvioProfileIndex != nil }
        guard !nuvioProfiles.isEmpty else { return }
        let indices = nuvioProfiles.compactMap(\.nuvioProfileIndex)
        let remoteMap = await NuvioSyncService.shared.pullAllPirateFlixProfileConfigs(profileIndices: indices)
        for prof in nuvioProfiles {
            guard let idx = prof.nuvioProfileIndex else { continue }
            let localTs = getProfileConfigUpdatedAt(for: prof)
            let localTvTs = getProfileTvModeUpdatedAt(for: prof)
            let hasLocalRatings = (UserDefaults.standard.data(forKey: scopedRatingsKey(for: prof.id))?.count ?? 0) > 4
            let hasLocalTvFavs = (UserDefaults.standard.data(forKey: tvFavsPrefix + tvScopeKey(for: prof))?.count ?? 0) > 4
            let hasLocalCustom = !(prof.avatarImageBase64 ?? "").isEmpty ||
                !(prof.avatarImageUrl ?? "").isEmpty ||
                isProfileTvMode(prof) ||
                isProfileKidsMode(prof) ||
                !(prof.tmdbApiKey ?? "").isEmpty ||
                hasLocalRatings ||
                hasLocalTvFavs
            if let remote = remoteMap[idx] {
                let remoteTs = (remote["updatedAtMs"] as? NSNumber)?.int64Value ?? 0
                let remoteTvTs = (remote["tvModeUpdatedAtMs"] as? NSNumber)?.int64Value ?? remoteTs
                let remoteTvVal = remote["isTvMode"] as? Bool
                let remoteTvFlagNewer = (remoteTvVal != nil) &&
                    (remoteTvTs > localTvTs || (localTvTs == 0 && remoteTvVal! != isProfileTvMode(prof)))
                if remoteTs > localTs || localTs == 0 || remoteTvFlagNewer {
                    let needsBackfill = applyRemoteProfileConfig(for: prof, cfg: remote)
                    if needsBackfill || localTs > remoteTs {
                        let updatedProf = profiles.first(where: { $0.id == prof.id }) ?? prof
                        let pushTs = max(Int64(Date().timeIntervalSince1970 * 1000.0), remoteTs + 1)
                        setProfileConfigUpdatedAt(for: updatedProf, ts: pushTs)
                        let snapshot = buildProfileConfigDict(for: updatedProf, updatedAtMs: pushTs)
                        _ = await NuvioSyncService.shared.pushPirateFlixProfileConfig(profileIndex: idx, config: snapshot)
                    }
                } else if localTs > remoteTs || localTvTs > remoteTvTs {
                    let pushTs = max(localTs, localTvTs)
                    let snapshot = buildProfileConfigDict(for: prof, updatedAtMs: pushTs)
                    _ = await NuvioSyncService.shared.pushPirateFlixProfileConfig(profileIndex: idx, config: snapshot)
                }
            } else if localTs > 0 || hasLocalCustom {
                let pushTs = localTs > 0 ? localTs : Int64(Date().timeIntervalSince1970 * 1000.0)
                setProfileConfigUpdatedAt(for: prof, ts: pushTs)
                let snapshot = buildProfileConfigDict(for: prof, updatedAtMs: pushTs)
                _ = await NuvioSyncService.shared.pushPirateFlixProfileConfig(profileIndex: idx, config: snapshot)
            }
        }
        persist()
    }

    func isFavorite(_ item: MetaPreview) -> Bool {
        favorites.contains { $0.uniqueKey == item.uniqueKey }
    }

    func refreshHome() async {
        guard let profile = activeProfile else {
            manifest = nil
            homeHero = nil
            homeRows = []
            return
        }
        if isProfileTvMode(profile) {
            await refreshTvHome(profile: profile)
            return
        }
        refreshHomeGeneration &+= 1
        let gen = refreshHomeGeneration
        isLoadingHome = true
        errorMessage = nil
        defer {
            if gen == refreshHomeGeneration {
                isLoadingHome = false
            }
        }

        do {
            let loadedManifest = try await StremioClient.shared.fetchManifest(manifestURL: profile.manifestURL)
            guard gen == refreshHomeGeneration else { return }
            self.manifest = loadedManifest
            let base = StremioClient.shared.baseURL(from: profile.manifestURL)
            let visibleCatalogs = Array((loadedManifest.catalogs ?? [])
                .filter { $0.isHomeVisible && ($0.type == "movie" || $0.type == "series" || $0.type == "anime") }
                .filter { !StremioClient.shouldExcludeHomeCatalog(title: StremioClient.translateCatalogTitle($0.displayName, type: $0.type), id: $0.id) }
                .prefix(10))

            // Chargement parallèle : Top 10 France multi-plateformes + lignes intégrées + catalogues AIOStreams propres
            let kidsMode = isProfileKidsMode(profile)
            async let builtInRowsTask = StremioClient.shared.fetchBuiltInHomeRows(apiKey: effectiveTmdbApiKey, maxItems: 42, kidsMode: kidsMode)
            async let top10MoviesTask = StremioClient.shared.fetchTop10France(type: "movie", apiKey: effectiveTmdbApiKey, kidsMode: kidsMode)
            async let top10SeriesTask = StremioClient.shared.fetchTop10France(type: "series", apiKey: effectiveTmdbApiKey, kidsMode: kidsMode)
            let indexedAddonRows: [(Int, HomeRow)] = kidsMode ? [] : await withTaskGroup(of: (Int, HomeRow?).self) { group in
                for (index, cat) in visibleCatalogs.enumerated() {
                    group.addTask {
                        let frTitle = StremioClient.translateCatalogTitle(cat.displayName, type: cat.type)
                        guard !StremioClient.shouldExcludeHomeCatalog(title: frTitle, id: cat.id) else { return (index, nil) }
                        if let metas = try? await StremioClient.shared.fetchCatalog(base: base, type: cat.type, catalogId: cat.id),
                           !metas.isEmpty {
                            let row = HomeRow(id: cat.uniqueKey, title: frTitle, type: cat.type, items: Array(metas.prefix(42)))
                            return (index, row)
                        }
                        return (index, nil)
                    }
                }
                var collected: [(Int, HomeRow)] = []
                for await (idx, row) in group {
                    if let row { collected.append((idx, row)) }
                }
                return collected.sorted { $0.0 < $1.0 }
            }
            let builtInRows = await builtInRowsTask
            let top10M = await top10MoviesTask
            let top10S = await top10SeriesTask
            guard gen == refreshHomeGeneration else { return }
            if !top10M.isEmpty { self.top10FranceMovies = top10M }
            if !top10S.isEmpty { self.top10FranceSeries = top10S }
            self.top10FranceDateIso = StremioClient.todayParisIso()

            var seenTitles = Set<String>()
            var rows: [HomeRow] = []
            for r in builtInRows + indexedAddonRows.map(\.1) {
                let norm = r.title.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
                if !norm.isEmpty && seenTitles.insert(norm).inserted {
                    rows.append(r)
                }
            }
            self.homeRows = rows

            // Carrousel Hero évolutif : dernières sorties cinéma & plateformes streaming (TMDB) + fallback catalogues récents
            var slides = await StremioClient.shared.fetchHeroReleases(apiKey: effectiveTmdbApiKey, kidsMode: kidsMode)
            guard gen == refreshHomeGeneration else { return }
            if slides.count < 4 {
                var seen = Set(slides.map(\.id))
                let allItems = rows.flatMap(\.items)
                    .sorted { StremioClient.releaseYear(from: $0.releaseInfo) > StremioClient.releaseYear(from: $1.releaseInfo) }
                for item in allItems {
                    if slides.count >= 8 { break }
                    guard !seen.contains(item.uniqueKey) else { continue }
                    seen.insert(item.uniqueKey)
                    let yr = StremioClient.releaseYear(from: item.releaseInfo)
                    let badge = item.type == "series"
                        ? (yr >= 2025 ? "Série récente • Streaming" : "Série à la une")
                        : (yr >= 2025 ? "Sortie récente" : "Film à la une")
                    slides.append(HeroSlide(item: item, badge: badge))
                }
            }

            self.heroSlides = slides
            self.homeHero = slides.first?.item ?? rows.first?.items.first
            syncTopShelfCache()
            if nuvioEmail != nil {
                await syncWithNuvio(pullProfiles: false)
            } else {
                await repairWatchHistoryMetadata(force: false)
            }
            if traktUsername != nil {
                await syncWithTrakt()
            }
            if simklUsername != nil {
                await syncWithSimkl()
            }
            await refreshPersonalizedRecommendations()
            if releaseNotificationsEnabled {
                Task { await self.refreshCalendar(force: false) }
            }
        } catch {
            if gen == refreshHomeGeneration {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func refreshTop10FranceIfNewDay() async {
        guard let profile = activeProfile, !isProfileTvMode(profile) else { return }
        let today = StremioClient.todayParisIso()
        if top10FranceDateIso == today && !top10FranceMovies.isEmpty && !top10FranceSeries.isEmpty { return }
        let kidsMode = isProfileKidsMode(profile)
        async let tm = StremioClient.shared.fetchTop10France(type: "movie", apiKey: effectiveTmdbApiKey, kidsMode: kidsMode)
        async let ts = StremioClient.shared.fetchTop10France(type: "series", apiKey: effectiveTmdbApiKey, kidsMode: kidsMode)
        let m = await tm
        let s = await ts
        if !m.isEmpty { self.top10FranceMovies = m }
        if !s.isEmpty { self.top10FranceSeries = s }
        if !m.isEmpty || !s.isEmpty { self.top10FranceDateIso = today }
    }

    private func refreshTvHome(profile: AddonProfile) async {
        refreshHomeGeneration &+= 1
        let gen = refreshHomeGeneration
        tvStatusMessage = ""
        errorMessage = nil
        homeRows = []
        heroSlides = []
        homeHero = nil
        recommendedForYou = []
        recommendedMoviesForYou = []
        recommendedSeriesForYou = []
        becauseYouWatchedTitle = nil
        becauseYouWatchedItems = []
        top10FranceMovies = []
        top10FranceSeries = []
        loadTvScopedData(for: profile)

        let tk = tvScopeKey(for: profile)
        if tvChannels.isEmpty,
           let cachedData = UserDefaults.standard.data(forKey: "pinceflix_tv_cache_\(tk)"),
           let cachedList = try? JSONDecoder().decode([TvChannelItem].self, from: cachedData),
           !cachedList.isEmpty {
            let organizedCached = await Task.detached(priority: .userInitiated) {
                TvCatalogOrganizer.organize(cachedList)
            }.value
            guard gen == refreshHomeGeneration else { return }
            self.tvChannels = organizedCached.channels
            self.tvCategories = organizedCached.categories
            self.tvSportDisciplines = organizedCached.sportDisciplines
        }
        isLoadingTvHome = tvChannels.isEmpty
        defer {
            if gen == refreshHomeGeneration {
                isLoadingTvHome = false
            }
        }

        let urls = Array(NSOrderedSet(array: [profile.manifestURL] + (profile.extraManifestURLs ?? [])).compactMap { $0 as? String })
        var loadedManifests: [(String, StremioManifest)] = []
        for u in urls {
            if let mf = try? await StremioClient.shared.fetchManifest(manifestURL: u) {
                loadedManifests.append((StremioClient.shared.baseURL(from: u), mf))
            }
        }
        guard gen == refreshHomeGeneration else { return }
        if let first = loadedManifests.first?.1 {
            self.manifest = first
        }

        var channelMap: [String: TvChannelItem] = [:]
        var orderedChannels: [TvChannelItem] = []
        var catOrder: [String] = []
        var catSeen = Set<String>()
        var num = 1

        for (base, mf) in loadedManifests {
            let visible = (mf.catalogs ?? []).filter(\.isHomeVisible)
            var tvCats = visible.filter(\.isTvCatalog)
            if tvCats.isEmpty {
                tvCats = visible.filter { c in
                    let low = c.id.lowercased()
                    return !low.contains("tmdb") && !low.contains("cinemeta") && !low.contains("trakt")
                }
            }
            let fetched: [(CatalogDescriptor, [MetaPreview])] = await withTaskGroup(of: (Int, CatalogDescriptor, [MetaPreview]).self) { group in
                for (i, cat) in tvCats.prefix(24).enumerated() {
                    group.addTask {
                        let metas = (try? await StremioClient.shared.fetchCatalog(base: base, type: cat.type, catalogId: cat.id)) ?? []
                        return (i, cat, metas)
                    }
                }
                var rows: [(Int, CatalogDescriptor, [MetaPreview])] = []
                for await r in group { rows.append(r) }
                return rows.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2) }
            }
            guard gen == refreshHomeGeneration else { return }
            for (cat, metas) in fetched where !metas.isEmpty {
                let catName = cat.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !catName.isEmpty && catSeen.insert(catName).inserted {
                    catOrder.append(catName)
                }
                for m in metas {
                    let idLow = m.id.lowercased()
                    if (idLow.hasPrefix("tt") || idLow.hasPrefix("tmdb:")) && (m.type == "movie" || m.type == "series") { continue }
                    let key = "\(m.type):\(m.id)"
                    if channelMap[key] == nil {
                        let ch = TvChannelItem(
                            id: m.id,
                            type: m.type,
                            name: m.name,
                            logo: m.poster ?? m.background,
                            category: catName.isEmpty ? "TV en direct" : catName,
                            genres: m.genres ?? [],
                            channelNumber: num,
                            sourceBaseUrl: base
                        )
                        num += 1
                        channelMap[key] = ch
                        orderedChannels.append(ch)
                        for g in (m.genres ?? []).prefix(2) {
                            let cleanG = g.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !cleanG.isEmpty && catSeen.insert(cleanG).inserted {
                                catOrder.append(cleanG)
                            }
                        }
                    }
                }
            }
        }

        let snapshotChannels = orderedChannels
        let organized = await Task.detached(priority: .userInitiated) {
            TvCatalogOrganizer.organize(snapshotChannels)
        }.value
        guard gen == refreshHomeGeneration else { return }
        self.tvChannels = organized.channels
        self.tvCategories = organized.categories
        self.tvSportDisciplines = organized.sportDisciplines
        if tvSelectedCategory != "__all__" && tvSelectedCategory != "__favs__" && !organized.categories.contains(tvSelectedCategory) {
            tvSelectedCategory = "__all__"
        }
        if !organized.channels.isEmpty {
            let toCache = Array(organized.channels.prefix(500))
            Task.detached(priority: .utility) {
                if let encoded = try? JSONEncoder().encode(toCache) {
                    UserDefaults.standard.set(encoded, forKey: "pinceflix_tv_cache_\(tk)")
                }
            }
        }
        self.refreshTvEpg(forceFull: true)
    }
}
