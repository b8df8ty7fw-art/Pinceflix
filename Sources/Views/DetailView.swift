import SwiftUI
import UIKit

private struct DetailSagaRowView: View {
    let saga: StremioClient.SagaResult
    let currentIds: Set<String>
    let currentName: String
    let isTV: Bool

    @State private var storyOrderMode: Bool = false

    private var sortedItems: [StremioClient.SagaEntry] {
        StremioClient.sortSagaEntries(saga.items, storyOrderMode: storyOrderMode)
    }

    private var normalizedCurrentName: String {
        CinephileAssistant.normTitle(currentName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("🎬 Saga « \(saga.name) » (\(sortedItems.count))")
                        .font(isTV ? .title3.bold() : .headline.bold())
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(
                        storyOrderMode
                            ? (saga.hasStoryOrder
                                ? "Ordre scénaristique (chronologie de l'histoire)"
                                : "Ordre scénaristique (identique aux dates de sortie)")
                            : "Ordre chronologique des dates de sortie"
                    )
                    .font(isTV ? .caption : .caption2)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(red: 0.58, green: 0.77, blue: 0.99))
                }
                Spacer(minLength: 8)
                Button {
                    storyOrderMode.toggle()
                } label: {
                    Text(storyOrderMode ? "🎬 Scénaristique ⇄ Dates" : "📅 Date de sortie ⇄ Scénario")
                        .font(isTV ? .caption.bold() : .caption2.bold())
                }
                .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: storyOrderMode, horizontalPadding: isTV ? 18 : 12, verticalPadding: isTV ? 10 : 7))
                .accessibilityLabel("Inverser l'ordre entre dates de sortie et ordre scénaristique")
            }
            .padding(.horizontal, isTV ? 42 : 16)
            #if os(tvOS)
            .focusSection()
            #endif

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: isTV ? 28 : 14) {
                    ForEach(Array(sortedItems.enumerated()), id: \.element.id) { idx, entry in
                        let entryBaseId = entry.id.split(separator: ":").first.map { String($0).lowercased() } ?? ""
                        let isCur = (!entryBaseId.isEmpty && currentIds.contains(entryBaseId))
                            || (normalizedCurrentName.count >= 4 && CinephileAssistant.normTitle(entry.name) == normalizedCurrentName)
                        let dateDisp = StremioClient.formatSagaDateVisible(entry.releaseDate)
                        let metaDisp: String = {
                            var parts: [String] = []
                            if !dateDisp.isEmpty { parts.append("📅 \(dateDisp)") }
                            if storyOrderMode && !entry.storyNote.isEmpty { parts.append(entry.storyNote) }
                            return parts.joined(separator: " • ")
                        }()
                        let cardItem = entry.toPreview(releaseDisplayOverride: metaDisp.isEmpty ? entry.releaseDate : metaDisp)
                        NavigationLink(destination: DetailView(preview: entry.toPreview())) {
                            ZStack(alignment: .topLeading) {
                                PosterCardView(item: cardItem)
                                Text(storyOrderMode ? "🎬 #\(idx + 1)" : "#\(idx + 1)")
                                    .font(.system(size: isTV ? 13 : 10, weight: .black))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(Color.black.opacity(0.84))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(isCur ? AppBrandTheme.accent : Color.white.opacity(0.25), lineWidth: 1)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .padding(6)
                                if isCur {
                                    Text("EN COURS")
                                        .font(.system(size: isTV ? 11 : 9, weight: .heavy))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(AppBrandTheme.accent)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                        .frame(maxWidth: .infinity, alignment: .topTrailing)
                                        .padding(6)
                                }
                            }
                        }
                        #if os(tvOS)
                        .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 10))
                        #else
                        .buttonStyle(.plain)
                        #endif
                    }
                }
                .padding(.horizontal, isTV ? 42 : 16)
                .padding(.vertical, 6)
            }
            #if os(tvOS)
            .focusSection()
            #endif
        }
        .padding(.top, 12)
    }
}

struct PlaybackRequest: Identifiable {
    let id = UUID()
    let preview: MetaPreview
    let streams: [StremioStream]
    let startIndex: Int
    let subtitles: [StremioSubtitle]
    let selectedSubtitle: StremioSubtitle?
    let title: String
    let episodeId: String?
    let episodeTitle: String?
    let allEpisodes: [VideoEpisode]
    let startAtSeconds: Double
    var originalLanguage: String? = nil
    var isAnimation: Bool = false
    var canonicalContentId: String? = nil
    var isLiveTv: Bool = false
    var isTrailer: Bool = false
    var tvChannel: TvChannelItem? = nil
}

struct DetailView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismissDetail
    let preview: MetaPreview
    var autoResumeEpisodeId: String? = nil
    var autoPlayOnOpen: Bool = false

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSizeClass
    #endif

    @State private var detail: MetaDetail?
    @State private var resolvedTmdbId: Int?
    @State private var resolvedStreamBaseId: String?
    @State private var frenchEpisodesBySeason: [Int: [Int: TMDBFrenchEpisode]] = [:]
    @State private var loadedFrenchSeasons: Set<Int> = []
    @State private var isDescExpanded = false
    @State private var showSourcesSection = false
    @State private var showSubsSection = false
    @State private var showWatchPartySheet = false
    @State private var streams: [StremioStream] = []
    @State private var subtitles: [StremioSubtitle] = []
    @State private var selectedSubtitle: StremioSubtitle?
    @State private var isLoading = true
    @State private var selectedSeason: Int = 1
    @State private var selectedEpisodeId: String?
    @State private var didInitialEpisodeScroll = false
    @State private var scrollToEpisodeTargetId: String? = nil
    @State private var scrollToEpisodeNonce: Int = 0
    @State private var activePlayback: PlaybackRequest?
    @State private var didLaunchPlaybackInDetail: Bool = false
    @State private var errorMessage: String?
    @State private var unavailableLangMessage: String?
    @State private var showUnavailableAlert = false
    @State private var pendingLaunchAfterLoad = false
    @State private var credits: [CastMember] = []
    @State private var sagaResult: StremioClient.SagaResult? = nil
    @State private var similarRecommendations: [MetaPreview] = []
    @State private var trailerBundle: TrailerBundle? = nil
    @State private var isLoadingTrailer: Bool = false
    @State private var trailerErrorMsg: String? = nil
    @State private var srcLangFilter: String = "all"
    @State private var srcQualFilter: String = "all"
    @FocusState private var isPlayButtonFocused: Bool
    #if os(tvOS)
    @FocusState private var focusedEpisodeId: String?
    #endif

    private func frenchEpisode(for ep: VideoEpisode) -> TMDBFrenchEpisode? {
        guard let epNum = ep.episode else { return nil }
        let s = ep.season ?? 1
        return frenchEpisodesBySeason[s]?[epNum]
    }

    private var playableStreams: [StremioStream] {
        streams.filter { $0.playableURL != nil }
    }

    private var sortedAllEpisodes: [VideoEpisode] {
        (detail?.videos ?? []).sorted { lhs, rhs in
            let s1 = lhs.season ?? 1
            let s2 = rhs.season ?? 1
            let k1 = (s1 == 0) ? 9998 : s1
            let k2 = (s2 == 0) ? 9998 : s2
            if k1 != k2 { return k1 < k2 }
            return (lhs.episode ?? 0) < (rhs.episode ?? 0)
        }
    }

    private var orderedSeasons: [Int] {
        let raw = Array(Set(sortedAllEpisodes.compactMap(\.season))).sorted()
        return raw.filter { $0 > 0 } + raw.filter { $0 == 0 }
    }

    private var currentEpisodeObj: VideoEpisode? {
        guard let epId = selectedEpisodeId else { return nil }
        return sortedAllEpisodes.first { $0.id == epId }
    }

    private var isLargeScreen: Bool {
        #if os(tvOS)
        return true
        #else
        return hSizeClass == .regular
        #endif
    }

    private var isTV: Bool {
        #if os(tvOS)
        return true
        #else
        return false
        #endif
    }

    private var selectedEpisodeBadge: String? {
        if let ep = currentEpisodeObj, let s = ep.season, let e = ep.episode {
            return String(format: "S%02dE%02d", s, e)
        }
        if let (s, e) = AppState.extractSeasonEpisode(from: selectedEpisodeId ?? autoResumeEpisodeId) {
            return String(format: "S%02dE%02d", s, e)
        }
        return nil
    }

    private var playButtonTitle: String {
        let epPart: String
        if let ep = currentEpisodeObj {
            epPart = " • Ép. \(ep.episode ?? 1) • S\(ep.season ?? 1)"
        } else if let badge = selectedEpisodeBadge {
            epPart = " • \(badge)"
        } else {
            epPart = ""
        }
        if savedResumeSeconds >= 5 {
            return "Reprendre (\(formatShortTime(savedResumeSeconds)))\(epPart)"
        }
        return "Lecture\(epPart)"
    }

    private var savedResumeSeconds: Double {
        let altIds = [detail?.imdb_id, resolvedStreamBaseId].compactMap { $0 }.filter { !$0.isEmpty }
        return appState.savedPosition(
            for: preview.uniqueKey,
            episodeId: selectedEpisodeId ?? autoResumeEpisodeId,
            alternateIds: altIds,
            titleHint: detail?.name ?? preview.name
        )
    }

    private var detailIsMovie: Bool {
        (detail?.type ?? preview.type) == "movie"
    }

    private var movieDurationLabel: String? {
        guard detailIsMovie else { return nil }
        return StremioClient.formatMovieRuntimeFr(detail?.runtime)
    }

    private var seriesCountsLabel: String? {
        guard !detailIsMovie else { return nil }
        let regular = sortedAllEpisodes.filter { ($0.season ?? 0) > 0 }
        let effective = regular.isEmpty ? sortedAllEpisodes : regular
        let sCount = max(Set(effective.compactMap(\.season).filter { $0 > 0 }).count, detail?.numberOfSeasons ?? 0)
        let eCount = max(effective.count, detail?.numberOfEpisodes ?? 0)
        var parts: [String] = []
        if sCount > 0 { parts.append("\(sCount) \(sCount > 1 ? "saisons" : "saison")") }
        if eCount > 0 { parts.append("\(eCount) \(eCount > 1 ? "épisodes" : "épisode")") }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    private var seriesStatusBadge: (label: String, kind: String)? {
        guard !detailIsMovie else { return nil }
        return StremioClient.normalizeSeriesStatusFr(detail?.status, releaseInfo: detail?.rawReleaseInfo ?? detail?.releaseInfo ?? preview.releaseInfo)
    }

    @ViewBuilder
    private var detailMetaInfoBar: some View {
        HStack(spacing: isTV ? 14 : 10) {
            if let rating = detail?.imdbRating ?? preview.imdbRating, !rating.isEmpty {
                Text("★ \(rating)")
                    .fontWeight(.bold)
                    .foregroundStyle(.green)
            }
            if let rawYear = detail?.releaseInfo ?? preview.releaseInfo,
               let formattedDate = StremioClient.formatFrenchDate(rawYear) {
                Text(formattedDate)
            }
            if let dur = movieDurationLabel {
                Text("⏱ \(dur)")
                    .fontWeight(.semibold)
                    .padding(.horizontal, isTV ? 12 : 8)
                    .padding(.vertical, isTV ? 4 : 2)
                    .background(Color.white.opacity(0.14), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.24), lineWidth: 1))
                    .foregroundStyle(.white)
            }
            if let counts = seriesCountsLabel {
                Text(counts)
                    .fontWeight(.semibold)
                    .padding(.horizontal, isTV ? 12 : 8)
                    .padding(.vertical, isTV ? 4 : 2)
                    .background(Color.white.opacity(0.14), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.24), lineWidth: 1))
                    .foregroundStyle(.white)
            }
            if let st = seriesStatusBadge {
                let bgColor: Color = st.kind == "ongoing" ? Color.green.opacity(0.22) : (st.kind == "canceled" ? Color.red.opacity(0.24) : Color.gray.opacity(0.24))
                let borderColor: Color = st.kind == "ongoing" ? Color.green.opacity(0.6) : (st.kind == "canceled" ? Color.red.opacity(0.6) : Color.gray.opacity(0.55))
                let txtColor: Color = st.kind == "ongoing" ? Color(red: 0.53, green: 0.94, blue: 0.67) : (st.kind == "canceled" ? Color(red: 0.99, green: 0.65, blue: 0.65) : Color(red: 0.89, green: 0.91, blue: 0.94))
                Text(st.label)
                    .fontWeight(.bold)
                    .padding(.horizontal, isTV ? 12 : 8)
                    .padding(.vertical, isTV ? 4 : 2)
                    .background(bgColor, in: Capsule())
                    .overlay(Capsule().stroke(borderColor, lineWidth: 1))
                    .foregroundStyle(txtColor)
            }
            if let genres = detail?.genres ?? preview.genres, !genres.isEmpty {
                Text(genres.prefix(3).joined(separator: " • "))
                    .lineLimit(1)
            }
        }
        .font(isTV ? .headline : .subheadline)
        .foregroundStyle(.white.opacity(0.88))
    }

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: isLargeScreen ? 26 : 18) {
                    // Header / Backdrop : Cinéma Grand Écran (iPad/Apple TV) vs Mobile (iPhone)
                    ZStack(alignment: .bottomLeading) {
                        CachedAsyncImage(urlString: detail?.background ?? detail?.poster ?? preview.background ?? preview.poster) {
                            Rectangle().fill(Color.white.opacity(0.08))
                        }
                        .frame(height: backdropHeight)
                        .clipped()
                        .overlay(
                            ZStack {
                                LinearGradient(
                                    colors: [.clear, Color.black.opacity(0.35), Color(red: 0.05, green: 0.05, blue: 0.07)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                if isLargeScreen {
                                    LinearGradient(
                                        colors: [Color(red: 0.05, green: 0.05, blue: 0.07).opacity(0.92), Color.black.opacity(0.38), .clear],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                }
                            }
                        )

                        VStack(alignment: .leading, spacing: isTV ? 14 : 8) {
                            OfficialTitleLogoView(
                                item: preview,
                                maxHeight: isTV ? 128 : (isLargeScreen ? 92 : 66),
                                maxWidth: isTV ? 560 : (isLargeScreen ? 420 : 280),
                                fallbackFont: isTV ? .system(size: 50, weight: .black) : (isLargeScreen ? .system(size: 36, weight: .black) : .largeTitle.bold()),
                                alignment: .leading
                            )
                            .frame(maxWidth: isTV ? 860 : (isLargeScreen ? 580 : .infinity), alignment: .leading)

                            detailMetaInfoBar

                            // Sur Grand Écran (iPad & Apple TV) : synopsis + boutons directement dans le billboard façon Netflix !
                            if isLargeScreen {
                                if let desc = detail?.description ?? preview.description, !desc.isEmpty {
                                    Text(desc)
                                        .font(isTV ? .callout : .subheadline)
                                        .foregroundStyle(.white.opacity(0.88))
                                        .lineLimit(isTV ? 3 : 3)
                                        .frame(maxWidth: isTV ? 820 : 560, alignment: .leading)
                                }

                                HStack(spacing: isTV ? 16 : 12) {
                                    // Bouton Lecture / Reprendre TOUJOURS affiché et focalisé en 1er dès l'ouverture (jamais sur Ma liste !)
                                    Button {
                                        if !playableStreams.isEmpty {
                                            launchPlayer(startIndex: 0, resume: savedResumeSeconds >= 5)
                                        } else if isLoading {
                                            pendingLaunchAfterLoad = true
                                        } else {
                                            pendingLaunchAfterLoad = true
                                            Task { await retryCurrentStreams() }
                                        }
                                    } label: {
                                        HStack(spacing: 10) {
                                            if pendingLaunchAfterLoad && playableStreams.isEmpty {
                                                ProgressView()
                                                Text("Lancement...")
                                            } else if !playableStreams.isEmpty || isLoading {
                                                Label(playButtonTitle, systemImage: "play.fill")
                                            } else {
                                                Label("Réessayer la lecture", systemImage: "arrow.clockwise")
                                            }
                                        }
                                        .font(isTV ? .headline.bold() : .subheadline.bold())
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: true, cornerRadius: 10, horizontalPadding: isTV ? 34 : 24, verticalPadding: isTV ? 16 : 12))
                                    .focused($isPlayButtonFocused)
                                    .accessibilityLabel(playButtonTitle)
                                    .contextMenu {
                                        Button {
                                            showSourcesSection = true
                                        } label: {
                                            Label("Choisir un flux (\(playableStreams.count) sources)", systemImage: "slider.horizontal.3")
                                        }
                                        let canonId = detail?.imdb_id ?? detail?.id ?? preview.id
                                        if preview.type == "movie" {
                                            let seen = appState.isMediaWatched(item: preview, canonicalId: canonId)
                                            Button {
                                                if seen { appState.unmarkMovieWatched(item: preview, canonicalContentId: canonId) }
                                                else { appState.markMovieWatched(item: preview, canonicalContentId: canonId) }
                                            } label: {
                                                Label(seen ? "Retirer ce film de « Déjà vu »" : "Marquer ce film comme déjà vu", systemImage: seen ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                                            }
                                        } else {
                                            Button {
                                                appState.markSeriesWatched(item: preview, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
                                            } label: {
                                                Label("Marquer toute la série comme vue", systemImage: "checkmark.circle.fill")
                                            }
                                        }
                                    }

                                    Button {
                                        appState.toggleFavorite(preview)
                                    } label: {
                                        Label("Ma liste", systemImage: appState.isFavorite(preview) ? "checkmark" : "plus")
                                            .font(isTV ? .headline.bold() : .subheadline.bold())
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.isFavorite(preview), unfocusedBackground: Color.white.opacity(0.2), cornerRadius: 10, horizontalPadding: isTV ? 24 : 18, verticalPadding: isTV ? 16 : 12))

                                    Button {
                                        appState.setRating(.liked, for: enrichedPreview)
                                    } label: {
                                        Image(systemName: appState.isLiked(preview) ? "hand.thumbsup.fill" : "hand.thumbsup")
                                            .font(isTV ? .headline.bold() : .subheadline.bold())
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.isLiked(preview), accentColor: Color.green.opacity(0.85), unfocusedBackground: Color.white.opacity(0.18), cornerRadius: 10, horizontalPadding: isTV ? 20 : 14, verticalPadding: isTV ? 16 : 12))
                                    .accessibilityLabel(appState.isLiked(preview) ? "J'aime actif — appuyez pour retirer" : "J'aime ce titre")

                                    Button {
                                        appState.setRating(.disliked, for: enrichedPreview)
                                    } label: {
                                        Image(systemName: appState.isDisliked(preview) ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                                            .font(isTV ? .headline.bold() : .subheadline.bold())
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.isDisliked(preview), accentColor: Color.red.opacity(0.85), unfocusedBackground: Color.white.opacity(0.18), cornerRadius: 10, horizontalPadding: isTV ? 20 : 14, verticalPadding: isTV ? 16 : 12))
                                    .accessibilityLabel(appState.isDisliked(preview) ? "Je n'aime pas actif — appuyez pour retirer" : "Je n'aime pas ce titre")

                                    Button {
                                        showWatchPartySheet = true
                                    } label: {
                                        Label(
                                            WatchPartyManager.shared.isActive ? "Party \(WatchPartyManager.shared.roomCode)" : "Watch Party",
                                            systemImage: "person.2.fill"
                                        )
                                        .font(isTV ? .headline.bold() : .subheadline.bold())
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: WatchPartyManager.shared.isActive, unfocusedBackground: Color.white.opacity(0.18), cornerRadius: 10, horizontalPadding: isTV ? 22 : 16, verticalPadding: isTV ? 16 : 12))

                                    Button {
                                        launchTrailer()
                                    } label: {
                                        Label(
                                            isLoadingTrailer ? "BA…" : (trailerBundle?.vf != nil && trailerBundle?.vo != nil ? "Bande-annonce (VF / VOSTFR)" : (trailerBundle?.vf != nil ? "Bande-annonce VF" : (trailerBundle?.vo != nil ? "Bande-annonce VOSTFR" : "Bande-annonce"))),
                                            systemImage: "film.fill"
                                        )
                                        .font(isTV ? .headline.bold() : .subheadline.bold())
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, unfocusedBackground: Color.white.opacity(0.18), cornerRadius: 10, horizontalPadding: isTV ? 22 : 16, verticalPadding: isTV ? 16 : 12))

                                    Button {
                                        withAnimation { showSourcesSection.toggle() }
                                    } label: {
                                        Label("Sources (\(playableStreams.count))", systemImage: "slider.horizontal.3")
                                            .font(isTV ? .headline.bold() : .subheadline.bold())
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: showSourcesSection, unfocusedBackground: Color.white.opacity(0.16), cornerRadius: 10, horizontalPadding: isTV ? 22 : 16, verticalPadding: isTV ? 16 : 12))

                                    Button {
                                        withAnimation { showSubsSection.toggle() }
                                    } label: {
                                        Label("ST (\(subtitles.filter(\.isFrench).count) FR)", systemImage: "captions.bubble.fill")
                                            .font(isTV ? .headline.bold() : .subheadline.bold())
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: showSubsSection, unfocusedBackground: Color.white.opacity(0.16), cornerRadius: 10, horizontalPadding: isTV ? 22 : 16, verticalPadding: isTV ? 16 : 12))

                                    #if !os(tvOS)
                                    Menu {
                                        let canonId = detail?.imdb_id ?? detail?.id ?? preview.id
                                        if preview.type == "movie" {
                                            let seen = appState.isMediaWatched(item: preview, canonicalId: canonId)
                                            Button {
                                                if seen { appState.unmarkMovieWatched(item: preview, canonicalContentId: canonId) }
                                                else { appState.markMovieWatched(item: preview, canonicalContentId: canonId) }
                                            } label: {
                                                Label(seen ? "Retirer ce film de « Déjà vu »" : "Marquer ce film comme déjà vu", systemImage: seen ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                                            }
                                        } else {
                                            Button {
                                                appState.markSeasonWatched(item: preview, season: selectedSeason, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
                                            } label: {
                                                Label("Marquer toute la saison \(selectedSeason) comme vue", systemImage: "checkmark.seal.fill")
                                            }
                                            Button {
                                                appState.markSeriesWatched(item: preview, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
                                            } label: {
                                                Label("Marquer toute la série comme vue", systemImage: "checkmark.circle.fill")
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "ellipsis")
                                            .font(.subheadline.bold())
                                            .foregroundStyle(.white)
                                            .frame(width: 44, height: 44)
                                            .background(Color.white.opacity(0.16))
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                    }
                                    .accessibilityLabel("Options Déjà vu")
                                    #endif
                                }
                                .padding(.top, 6)
                            }
                        }
                        .padding(isTV ? 42 : (isLargeScreen ? 28 : 16))
                    }

                    // Sur iPhone (Compact) : grand bouton blanc Lecture + barre 3 icônes + synopsis compact
                    if !isLargeScreen {
                        VStack(spacing: 10) {
                            Button {
                                if !playableStreams.isEmpty {
                                    launchPlayer(startIndex: 0, resume: savedResumeSeconds >= 5)
                                } else if isLoading {
                                    pendingLaunchAfterLoad = true
                                } else {
                                    pendingLaunchAfterLoad = true
                                    Task { await retryCurrentStreams() }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    if pendingLaunchAfterLoad && playableStreams.isEmpty {
                                        ProgressView().tint(.black)
                                        Text("Lancement...")
                                    } else if !playableStreams.isEmpty || isLoading {
                                        Label(playButtonTitle, systemImage: "play.fill")
                                    } else {
                                        Label("Réessayer la lecture", systemImage: "arrow.clockwise")
                                    }
                                }
                                .font(.headline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(.white)
                                .foregroundStyle(.black)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Lance immédiatement la meilleure source. Maintenez appuyé pour choisir un flux.")
                            .contextMenu {
                                Button {
                                    showSourcesSection = true
                                } label: {
                                    Label("Choisir un flux (\(playableStreams.count) sources)", systemImage: "slider.horizontal.3")
                                }
                                let canonId = detail?.imdb_id ?? detail?.id ?? preview.id
                                if preview.type == "movie" {
                                    let seen = appState.isMediaWatched(item: preview, canonicalId: canonId)
                                    Button {
                                        if seen { appState.unmarkMovieWatched(item: preview, canonicalContentId: canonId) }
                                        else { appState.markMovieWatched(item: preview, canonicalContentId: canonId) }
                                    } label: {
                                        Label(seen ? "Retirer ce film de « Déjà vu »" : "Marquer ce film comme déjà vu", systemImage: seen ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                                    }
                                } else {
                                    Button {
                                        appState.markSeriesWatched(item: preview, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
                                    } label: {
                                        Label("Marquer toute la série comme vue", systemImage: "checkmark.circle.fill")
                                    }
                                }
                            }

                            HStack(spacing: 10) {
                                Button {
                                    appState.toggleFavorite(preview)
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: appState.isFavorite(preview) ? "checkmark" : "plus")
                                            .font(.headline)
                                        Text("Ma liste")
                                            .font(.caption2.bold())
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(Color.white.opacity(0.08))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    appState.setRating(.liked, for: enrichedPreview)
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: appState.isLiked(preview) ? "hand.thumbsup.fill" : "hand.thumbsup")
                                            .font(.headline)
                                        Text("J'aime")
                                            .font(.caption2.bold())
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(appState.isLiked(preview) ? Color.green.opacity(0.75) : Color.white.opacity(0.08))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    appState.setRating(.disliked, for: enrichedPreview)
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: appState.isDisliked(preview) ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                                            .font(.headline)
                                        Text("Pas aimé")
                                            .font(.caption2.bold())
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(appState.isDisliked(preview) ? Color.red.opacity(0.75) : Color.white.opacity(0.08))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    showWatchPartySheet = true
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: "person.2.fill")
                                            .font(.headline)
                                        Text(WatchPartyManager.shared.isActive ? WatchPartyManager.shared.roomCode : "Party")
                                            .font(.caption2.bold())
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(WatchPartyManager.shared.isActive ? AppBrandTheme.accent.opacity(0.45) : Color.white.opacity(0.08))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    launchTrailer()
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: "film.fill")
                                            .font(.headline)
                                        Text(isLoadingTrailer ? "BA…" : (trailerBundle?.vf != nil && trailerBundle?.vo != nil ? "BA VF/VO" : (trailerBundle?.vf != nil ? "BA VF" : (trailerBundle?.vo != nil ? "BA VOSTFR" : "BA"))))
                                            .font(.caption2.bold())
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(Color.white.opacity(0.08))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    withAnimation { showSourcesSection.toggle() }
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: "slider.horizontal.3")
                                            .font(.headline)
                                        Text("Sources (\(playableStreams.count))")
                                            .font(.caption2.bold())
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(showSourcesSection ? Color.red.opacity(0.3) : Color.white.opacity(0.08))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    withAnimation { showSubsSection.toggle() }
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: "captions.bubble.fill")
                                            .font(.headline)
                                        Text("ST (\(subtitles.filter(\.isFrench).count) FR)")
                                            .font(.caption2.bold())
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(showSubsSection ? Color.red.opacity(0.3) : Color.white.opacity(0.08))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)

                                #if !os(tvOS)
                                Menu {
                                    let canonId = detail?.imdb_id ?? detail?.id ?? preview.id
                                    if preview.type == "movie" {
                                        let seen = appState.isMediaWatched(item: preview, canonicalId: canonId)
                                        Button {
                                            if seen { appState.unmarkMovieWatched(item: preview, canonicalContentId: canonId) }
                                            else { appState.markMovieWatched(item: preview, canonicalContentId: canonId) }
                                        } label: {
                                            Label(seen ? "Retirer ce film de « Déjà vu »" : "Marquer ce film comme déjà vu", systemImage: seen ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                                        }
                                    } else {
                                        Button {
                                            appState.markSeasonWatched(item: preview, season: selectedSeason, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
                                        } label: {
                                            Label("Marquer toute la saison \(selectedSeason) comme vue", systemImage: "checkmark.seal.fill")
                                        }
                                        Button {
                                            appState.markSeriesWatched(item: preview, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
                                        } label: {
                                            Label("Marquer toute la série comme vue", systemImage: "checkmark.circle.fill")
                                        }
                                    }
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: "ellipsis")
                                            .font(.headline)
                                        Text("Déjà vu")
                                            .font(.caption2.bold())
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(Color.white.opacity(0.08))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .accessibilityLabel("Options Déjà vu")
                                #endif
                            }
                        }
                        .padding(.horizontal)

                        if let desc = detail?.description ?? preview.description, !desc.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(desc)
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.88))
                                    .lineLimit(isDescExpanded ? nil : 3)
                                Button(isDescExpanded ? "Voir moins" : "Voir plus") {
                                    withAnimation { isDescExpanded.toggle() }
                                }
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal)
                        }
                    }

                    // Subtitles selector (collapsible)
                    if showSubsSection && !subtitles.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    Button("Désactivés") {
                                        selectedSubtitle = nil
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(selectedSubtitle == nil ? .red : .gray.opacity(0.3))

                                    ForEach(Array(subtitles.prefix(8).enumerated()), id: \.element.id) { idx, sub in
                                        Button("\(sub.displayLabel) #\(idx + 1)") {
                                            selectedSubtitle = sub
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(selectedSubtitle?.id == sub.id ? .red : .gray.opacity(0.3))
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }

                    // Alerte explicite si ni VF ni VOSTFR (VO pays + ST FR) disponible
                    if !isLoading, let unavail = unavailableLangMessage {
                        HStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .font(.title3)
                            Text(unavail)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.white)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .background(Color(red: 0.25, green: 0.08, blue: 0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, isTV ? 42 : 16)
                    }

                    // Distribution & Équipe (Acteurs, Doubleurs, Réalisateurs...) — accès direct à la filmographie complète FR
                    if !credits.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Distribution & Équipe")
                                .font(isTV ? .title3.bold() : .headline.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, isTV ? 42 : 16)

                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: isTV ? 22 : 14) {
                                    ForEach(credits) { member in
                                        NavigationLink(destination: PersonDetailView(person: member)) {
                                            CastAvatarCardView(member: member, isTV: isTV)
                                        }
                                        #if os(tvOS)
                                        .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 16))
                                        #else
                                        .buttonStyle(.plain)
                                        #endif
                                    }
                                }
                                .padding(.horizontal, isTV ? 42 : 16)
                                .padding(.vertical, 6)
                            }
                        }
                    }

                    // (Les sources sont affichées dans une feuille modale plein focus ci-dessous via .sheet(isPresented: $showSourcesSection))

                    // Saisons & Carrousel horizontal linéaire multi-saisons (S1 → S2 → ... sur 1 seule ligne + accès direct aux suggestions dessous !)
                    if !sortedAllEpisodes.isEmpty {
                        let seasons = orderedSeasons
                        let firstEpIdBySeason: [Int: String] = {
                            var m: [Int: String] = [:]
                            for ep in sortedAllEpisodes {
                                let s = ep.season ?? 1
                                if m[s] == nil { m[s] = ep.id }
                            }
                            return m
                        }()

                        if !seasons.isEmpty {
                            ScrollViewReader { seasonProxy in
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 10) {
                                        ForEach(seasons, id: \.self) { season in
                                            Button {
                                                selectedSeason = season
                                                if let firstId = firstEpIdBySeason[season] {
                                                    scrollToEpisodeTargetId = firstId
                                                    scrollToEpisodeNonce &+= 1
                                                }
                                                Task { await loadFrenchSeasonAndNext(season) }
                                            } label: {
                                                let canonId = detail?.imdb_id ?? detail?.id ?? preview.id
                                                let sEps = sortedAllEpisodes.filter { ($0.season ?? 1) == season }
                                                let allDone = !sEps.isEmpty && sEps.allSatisfy { appState.isEpisodeWatched(item: preview, season: $0.season, episode: $0.episode, canonicalId: canonId) }
                                                Text((season == 0 ? "Spéciaux" : "Saison \(season)") + (allDone ? " ✓" : ""))
                                                    .font(.subheadline.bold())
                                            }
                                            .id(season)
                                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: selectedSeason == season, horizontalPadding: 18, verticalPadding: 10))
                                            .contextMenu {
                                                let canonId = detail?.imdb_id ?? detail?.id ?? preview.id
                                                let sEps = sortedAllEpisodes.filter { ($0.season ?? 1) == season }
                                                let allDone = !sEps.isEmpty && sEps.allSatisfy { appState.isEpisodeWatched(item: preview, season: $0.season, episode: $0.episode, canonicalId: canonId) }
                                                Button {
                                                    if allDone {
                                                        appState.unmarkSeasonWatched(item: preview, season: season, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
                                                    } else {
                                                        appState.markSeasonWatched(item: preview, season: season, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
                                                    }
                                                } label: {
                                                    Label(allDone ? "Retirer la saison \(season) de « Déjà vu »" : "Marquer toute la saison \(season) comme vue", systemImage: allDone ? "arrow.uturn.backward.circle" : "checkmark.seal.fill")
                                                }
                                                if season > 1 {
                                                    Button {
                                                        appState.markSeasonsThroughWatched(item: preview, targetSeason: season, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
                                                    } label: {
                                                        Label("Marquer cette saison et les précédentes comme vues", systemImage: "checkmark.rectangle.stack.fill")
                                                    }
                                                }
                                                Button {
                                                    appState.markSeriesWatched(item: preview, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
                                                } label: {
                                                    Label("Marquer toute la série comme vue", systemImage: "checkmark.circle.fill")
                                                }
                                            }
                                        }
                                    }
                                    .padding(.horizontal, isTV ? 42 : (isLargeScreen ? 28 : 16))
                                }
                                .onChange(of: selectedSeason) { _, newS in
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        seasonProxy.scrollTo(newS, anchor: .center)
                                    }
                                    Task { await loadFrenchSeasonAndNext(newS) }
                                }
                                #if os(tvOS)
                                .focusSection()
                                #endif
                            }
                        }

                        // Carrousel horizontal unique continu de la 1re à la dernière saison (tvOS, iPadOS, macOS & iOS)
                        ScrollViewReader { epProxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: isTV ? 26 : (isLargeScreen ? 18 : 14)) {
                                    ForEach(sortedAllEpisodes) { ep in
                                        let epSeason = ep.season ?? 1
                                        let isSeasonStart = (firstEpIdBySeason[epSeason] == ep.id) && seasons.count > 1
                                        linearEpisodeCard(ep, isSeasonStart: isSeasonStart)
                                            .id(ep.id)
                                            #if os(tvOS)
                                            .focused($focusedEpisodeId, equals: ep.id)
                                            #else
                                            .onAppear {
                                                // Synchronise la saison active quand on défile au doigt / souris sur iPhone, iPad & Mac
                                                if selectedSeason != epSeason {
                                                    selectedSeason = epSeason
                                                }
                                            }
                                            #endif
                                    }
                                }
                                .padding(.horizontal, isTV ? 42 : (isLargeScreen ? 28 : 16))
                                .padding(.vertical, isTV ? 12 : 6)
                            }
                            #if os(tvOS)
                            .focusSection()
                            #endif
                            .onChange(of: scrollToEpisodeNonce) { _, _ in
                                if let targetId = scrollToEpisodeTargetId {
                                    withAnimation(.easeOut(duration: 0.25)) {
                                        epProxy.scrollTo(targetId, anchor: .leading)
                                    }
                                }
                            }
                            .onChange(of: selectedEpisodeId) { _, newId in
                                if !didInitialEpisodeScroll, let newId {
                                    didInitialEpisodeScroll = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                        epProxy.scrollTo(newId, anchor: .leading)
                                    }
                                }
                            }
                            #if os(tvOS)
                            .onChange(of: focusedEpisodeId) { _, newFocusId in
                                guard let newFocusId,
                                      let ep = sortedAllEpisodes.first(where: { $0.id == newFocusId }) else { return }
                                let s = ep.season ?? 1
                                if selectedSeason != s {
                                    selectedSeason = s
                                }
                            }
                            #endif
                        }
                    }

                    // Ligne « Saga » juste AU-DESSUS de « Parce que vous avez regardé » (dates de sortie + bascule ordre scénaristique)
                    if let saga = sagaResult, saga.items.count >= 2 {
                        DetailSagaRowView(
                            saga: saga,
                            currentIds: Set([resolvedStreamBaseId, detail?.imdb_id, detail?.id, preview.id].compactMap { $0?.split(separator: ":").first.map { String($0).lowercased() } }),
                            currentName: (detail?.name.isEmpty == false ? (detail?.name ?? preview.name) : preview.name),
                            isTV: isTV
                        )
                    }

                    // Section « Parce que vous avez regardé [Nom] » (en dessous du casting et des épisodes)
                    if !similarRecommendations.isEmpty {
                        becauseYouWatchedSection
                    }
                }
                .padding(.bottom, 40)
            }
            #if os(iOS)
            HStack(spacing: 0) {
                Color.clear
                    .frame(width: hSizeClass == .regular ? 44 : 22)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { dismissDetail() }
                    .accessibilityLabel("Fermer la fiche")
                Spacer()
                Color.clear
                    .frame(width: hSizeClass == .regular ? 44 : 22)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { dismissDetail() }
                    .accessibilityLabel("Fermer la fiche")
            }
            .ignoresSafeArea(edges: .vertical)
            #endif
        }
        .onAppear {
            #if os(tvOS)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                isPlayButtonFocused = true
            }
            #endif
        }
        .task {
            await loadAll()
        }
        .sheet(isPresented: $showWatchPartySheet) {
            let wpMedia = WatchPartyMedia(
                id: String((resolvedStreamBaseId ?? detail?.imdb_id ?? preview.id).split(separator: ":").first ?? Substring(preview.id)),
                type: preview.type,
                name: (detail?.name.isEmpty == false ? detail!.name : preview.name),
                poster: detail?.poster ?? preview.poster,
                episodeId: selectedEpisodeId
            )
            WatchPartySheetView(
                contextMedia: wpMedia,
                isCurrentlyPlaying: false,
                onStartPlayback: {
                    if !playableStreams.isEmpty {
                        launchPlayer(startIndex: 0, resume: false)
                    } else {
                        pendingLaunchAfterLoad = true
                    }
                }
            )
            .environmentObject(appState)
        }
        .fullScreenCover(item: $activePlayback, onDismiss: {
            didLaunchPlaybackInDetail = true
            syncContinueWatchingReturnAnchor()
            #if os(tvOS)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                isPlayButtonFocused = true
            }
            #endif
        }) { req in
            PlayerScreen(request: req)
                .environmentObject(appState)
        }
        .onDisappear {
            if appState.openedDetailFromRandom {
                appState.focusRandomRollNonce &+= 1
            } else if didLaunchPlaybackInDetail {
                syncContinueWatchingReturnAnchor()
                appState.restoreHomeCardNonce &+= 1
            }
        }
        .onChange(of: appState.returnToHomeTrigger) { _, _ in
            if !appState.openedDetailFromRandom {
                syncContinueWatchingReturnAnchor()
            }
            activePlayback = nil
            dismissDetail()
        }
        .sheet(isPresented: $showSourcesSection) {
            let screenCaps = StremioClient.DisplayScreenCapabilities.detect()
            let resolvedOrig = StremioClient.inferOriginalLanguage(
                raw: detail?.original_language,
                country: detail?.country,
                language: detail?.language,
                id: preview.id
            )
            let hasExtFr = subtitles.contains(where: \.isFrench)
            let canonId = (resolvedStreamBaseId?.hasPrefix("tt") == true ? resolvedStreamBaseId : detail?.imdb_id)
            let filteredStreams: [(Int, StremioStream)] = playableStreams.enumerated().filter { (_, st) in
                let langOk: Bool
                switch srcLangFilter {
                case "vf": langOk = StremioClient.streamMatchesPreferredLanguage(st, mode: .vf, originalLanguage: resolvedOrig, hasExternalFrenchSubs: hasExtFr)
                case "vostfr": langOk = StremioClient.streamMatchesPreferredLanguage(st, mode: .vostfr, originalLanguage: resolvedOrig, hasExternalFrenchSubs: hasExtFr)
                default: langOk = true
                }
                let qa = StremioClient.analyzeStreamQuality(st, caps: screenCaps, adaptToScreen: appState.adaptToScreen, maxQualityPref: appState.maxQualityPref)
                let qualOk: Bool
                switch srcQualFilter {
                case "2160": qualOk = qa.height >= 2160
                case "1080": qualOk = qa.height == 1080
                case "720": qualOk = qa.height == 720
                default: qualOk = true
                }
                return langOk && qualOk
            }
            NavigationStack {
                ZStack {
                    Color(red: 0.05, green: 0.05, blue: 0.08).ignoresSafeArea()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Écran : \(screenCaps.summaryLabel) • \(filteredStreams.count)/\(playableStreams.count) flux")
                                .font(.caption.bold())
                                .foregroundStyle(.white.opacity(0.72))
                                .padding(.horizontal)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach([("all", "Toutes langues"), ("vf", "VF"), ("vostfr", "VOSTFR")], id: \.0) { id, lbl in
                                        Button(lbl) { srcLangFilter = id }
                                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: srcLangFilter == id, horizontalPadding: 14, verticalPadding: 8))
                                    }
                                    ForEach([("all", "Toutes qualités"), ("2160", "4K"), ("1080", "1080p"), ("720", "720p")], id: \.0) { id, lbl in
                                        Button(lbl) { srcQualFilter = id }
                                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: srcQualFilter == id, horizontalPadding: 14, verticalPadding: 8))
                                    }
                                }
                                .padding(.horizontal)
                                .padding(.vertical, 4)
                            }
                            #if os(tvOS)
                            .focusSection()
                            #endif

                            if let errorMessage {
                                Text(errorMessage)
                                    .foregroundStyle(.red)
                                    .padding(.horizontal)
                            } else if filteredStreams.isEmpty {
                                Text(isLoading ? "Recherche des flux en cours…" : "Aucun flux correspondant aux filtres sélectionnés.")
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal)
                            } else {
                                LazyVStack(spacing: 10) {
                                    ForEach(filteredStreams, id: \.1.id) { idx, stream in
                                        let isLast = appState.isLastUsedStream(stream, for: enrichedPreview, canonicalId: canonId)
                                        let qa = StremioClient.analyzeStreamQuality(stream, caps: screenCaps, adaptToScreen: appState.adaptToScreen, maxQualityPref: appState.maxQualityPref)
                                        Button {
                                            showSourcesSection = false
                                            launchPlayer(startIndex: idx, resume: savedResumeSeconds >= 5, autoPickLanguageStream: false)
                                        } label: {
                                            HStack(spacing: 12) {
                                                VStack(alignment: .leading, spacing: 4) {
                                                    HStack(spacing: 8) {
                                                        Text("#\(idx + 1) • \(stream.displayName)")
                                                            .font(.subheadline.bold())
                                                        if isLast {
                                                            Text("✓ Dernière utilisée")
                                                                .font(.caption2.bold())
                                                                .padding(.horizontal, 8)
                                                                .padding(.vertical, 2)
                                                                .background(Color.green.opacity(0.24))
                                                                .clipShape(Capsule())
                                                        }
                                                        if let reason = qa.incompatibleReason {
                                                            Text("⚠ \(reason)")
                                                                .font(.caption2.bold())
                                                                .padding(.horizontal, 8)
                                                                .padding(.vertical, 2)
                                                                .background(Color.orange.opacity(0.24))
                                                                .clipShape(Capsule())
                                                        }
                                                    }
                                                    if !stream.displayDetails.isEmpty {
                                                        Text(stream.displayDetails)
                                                            .font(.caption)
                                                            .opacity(0.76)
                                                            .lineLimit(2)
                                                    }
                                                }
                                                Spacer()
                                                Image(systemName: "play.circle.fill")
                                                    .font(.title3)
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .buttonStyle(PirateFlixFocusRowButtonStyle(isSelected: isLast))
                                        .padding(.horizontal)
                                    }
                                }
                                #if os(tvOS)
                                .focusSection()
                                #endif
                            }
                        }
                        .padding(.vertical, 14)
                    }
                }
                .navigationTitle("Choisir un flux (\(playableStreams.count))")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fermer") { showSourcesSection = false }
                    }
                }
            }
        }
        .alert("VF et VOSTFR indisponibles", isPresented: $showUnavailableAlert) {
            if !playableStreams.isEmpty {
                Button("Voir les sources (\(playableStreams.count))") {
                    showSourcesSection = true
                }
            }
            Button("Compris", role: .cancel) {}
        } message: {
            Text(unavailableLangMessage ?? "Aucun flux VF ni VOSTFR n'a pu être trouvé pour ce contenu.")
        }
    }

    private func syncContinueWatchingReturnAnchor() {
        let items = appState.continueWatchingItems
        guard !items.isEmpty else { return }
        let targetBase = AppState.canonicalBaseId(preview.id)
        let targetName = preview.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).trimmingCharacters(in: .whitespacesAndNewlines)
        let match = items.first { entry in
            AppState.canonicalBaseId(entry.item.id) == targetBase
                || (!targetName.isEmpty && entry.item.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).trimmingCharacters(in: .whitespacesAndNewlines) == targetName)
        } ?? items.first
        if let entry = match {
            appState.rememberHomeCard(rowId: "home_row_cw", cardId: "cw::\(entry.item.uniqueKey)")
        }
    }

    @ViewBuilder
    private var becauseYouWatchedSection: some View {
        let rawDetailName = detail?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawPrevName = preview.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let recTitle: String = {
            if !rawDetailName.isEmpty && !StremioClient.isPoisonedAddonTitle(rawDetailName) { return rawDetailName }
            if !rawPrevName.isEmpty && !StremioClient.isPoisonedAddonTitle(rawPrevName) { return rawPrevName }
            return "ce titre"
        }()
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(isTV ? .headline.bold() : .subheadline.bold())
                    .foregroundStyle(AppBrandTheme.accent)
                Text("Parce que vous avez regardé « \(recTitle) »")
                    .font(isTV ? .title3.bold() : .headline.bold())
                    .foregroundStyle(.white)
                    .lineLimit(2)
            }
            .padding(.horizontal, isTV ? 42 : 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: isTV ? 28 : 14) {
                    ForEach(similarRecommendations, id: \.uniqueKey) { rec in
                        NavigationLink(destination: DetailView(preview: rec)) {
                            PosterCardView(item: rec)
                        }
                        #if os(tvOS)
                        .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 10))
                        #else
                        .buttonStyle(.plain)
                        #endif
                    }
                }
                .padding(.horizontal, isTV ? 42 : 16)
                .padding(.vertical, 6)
            }
            #if os(tvOS)
            .focusSection()
            #endif
        }
        .padding(.top, 12)
    }

    private var backdropHeight: CGFloat {
        #if os(tvOS)
        return 520
        #else
        return hSizeClass == .regular ? 410 : 240
        #endif
    }

    private var epThumbWidth: CGFloat {
        #if os(tvOS)
        return 240
        #else
        return 132
        #endif
    }

    private var epThumbHeight: CGFloat {
        #if os(tvOS)
        return 135
        #else
        return 74
        #endif
    }

    @ViewBuilder
    private func linearEpisodeCard(_ ep: VideoEpisode, isSeasonStart: Bool) -> some View {
        let fr = frenchEpisode(for: ep)
        let epSeason = ep.season ?? 1
        let epNum = ep.episode ?? 0
        let epTitle = fr?.name ?? ep.title ?? ep.name ?? "Épisode \(epNum)"
        let epOverview = (fr?.overview?.isEmpty == false ? fr?.overview : nil) ?? ep.overview
        let thumb = fr?.stillURL ?? ep.thumbnail ?? detail?.background ?? preview.background
        let canonId = detail?.imdb_id ?? detail?.id ?? preview.id
        let isWatched = appState.isEpisodeWatched(item: preview, season: ep.season, episode: ep.episode, canonicalId: canonId)
        let cardW: CGFloat = isTV ? 340 : (isLargeScreen ? 264 : 224)
        let cardH: CGFloat = isTV ? 192 : (isLargeScreen ? 148 : 126)
        let badgeTxt = isSeasonStart
            ? (epSeason == 0 ? "▶ SPÉCIAUX" : "▶ SAISON \(epSeason)")
            : String(format: "S%02dE%02d", epSeason, epNum)

        VStack(alignment: .leading, spacing: isTV ? 10 : 7) {
            Button {
                selectedSeason = epSeason
                selectedEpisodeId = ep.id
                Task {
                    await loadStreamsAndSubtitles(
                        for: ep.id,
                        season: ep.season,
                        episode: ep.episode,
                        autoPlay: appState.autoPlayFirstStream
                    )
                }
            } label: {
                VStack(alignment: .leading, spacing: isTV ? 10 : 7) {
                    ZStack {
                        CachedAsyncImage(urlString: thumb) {
                            Rectangle().fill(Color.white.opacity(0.1))
                        }
                        .frame(width: cardW, height: cardH)
                        .clipShape(RoundedRectangle(cornerRadius: isTV ? 12 : 10))

                        Image(systemName: "play.fill")
                            .font(isTV ? .title3.bold() : .caption.bold())
                            .foregroundStyle(.white)
                            .frame(width: isTV ? 50 : 36, height: isTV ? 50 : 36)
                            .background(Color.black.opacity(0.65))
                            .overlay(Circle().stroke(Color.white.opacity(0.9), lineWidth: isTV ? 2 : 1.5))
                            .clipShape(Circle())

                        VStack {
                            HStack {
                                Text(badgeTxt)
                                    .font(.system(size: isTV ? 12 : 10, weight: .black))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, isTV ? 10 : 7)
                                    .padding(.vertical, isTV ? 4 : 2)
                                    .background(isSeasonStart ? AppBrandTheme.accent : Color.black.opacity(0.74))
                                    .clipShape(Capsule())
                                Spacer()
                                if isWatched {
                                    Label("Vu", systemImage: "checkmark.circle.fill")
                                        .font(.system(size: isTV ? 11 : 10, weight: .bold))
                                        .padding(.horizontal, isTV ? 9 : 6)
                                        .padding(.vertical, isTV ? 4 : 2)
                                        .background(Color.green.opacity(0.88))
                                        .foregroundStyle(.white)
                                        .clipShape(Capsule())
                                }
                            }
                            .padding(isTV ? 10 : 6)
                            Spacer()
                        }
                        .frame(width: cardW, height: cardH)
                    }

                    HStack(spacing: 6) {
                        Text("\(epNum). \(epTitle)")
                            .font(isTV ? .headline : .subheadline.bold())
                            .foregroundStyle(selectedEpisodeId == ep.id ? .red : .white)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        let tvEpMeta = [
                            StremioClient.formatFrenchDate(fr?.air_date ?? ep.released),
                            (fr?.runtime ?? 0) > 0 ? "\(fr!.runtime!) min" : nil
                        ].compactMap { $0 }.joined(separator: " • ")
                        if !tvEpMeta.isEmpty {
                            Text(tvEpMeta)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    if let overview = epOverview, !overview.isEmpty {
                        Text(overview)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .frame(width: cardW, alignment: .leading)
            }
            #if os(tvOS)
            .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 12))
            #else
            .buttonStyle(.plain)
            #endif
            .contextMenu {
                episodeContextMenu(ep)
            }

            #if !os(tvOS)
            HStack {
                Spacer()
                Menu {
                    episodeContextMenu(ep)
                } label: {
                    Label("Déjà vu", systemImage: "ellipsis")
                        .font(.caption2.bold())
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Capsule())
                }
            }
            .frame(width: cardW)
            #endif
        }
    }

    @ViewBuilder
    private func episodeContextMenu(_ ep: VideoEpisode) -> some View {
        let canonId = detail?.imdb_id ?? detail?.id ?? preview.id
        let watched = appState.isEpisodeWatched(item: preview, season: ep.season, episode: ep.episode, canonicalId: canonId)
        Button {
            if watched {
                appState.unmarkEpisodeWatched(item: preview, episode: ep, canonicalContentId: canonId)
            } else {
                appState.markEpisodeWatched(item: preview, episode: ep, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
            }
        } label: {
            Label(watched ? "Retirer de « Déjà vu »" : "Marquer comme déjà vu", systemImage: watched ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
        }

        Button {
            appState.markEpisodesThroughWatched(item: preview, targetEpisode: ep, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
        } label: {
            Label("Marquer tous les épisodes précédents comme vus", systemImage: "checklist")
        }

        if let sNum = ep.season {
            Button {
                appState.markSeasonWatched(item: preview, season: sNum, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
            } label: {
                Label("Marquer toute la saison \(sNum) comme vue", systemImage: "checkmark.seal.fill")
            }
        }

        Button {
            appState.markSeriesWatched(item: preview, allEpisodes: sortedAllEpisodes, canonicalContentId: canonId)
        } label: {
            Label("Marquer toute la série comme vue", systemImage: "checkmark.circle.badge.plus")
        }
    }

    private func loadFrenchSeason(_ season: Int) async {
        guard !loadedFrenchSeasons.contains(season) else { return }
        loadedFrenchSeasons.insert(season)
        let imdbFallback = resolvedStreamBaseId ?? detail?.imdb_id ?? preview.id
        let baseMap = await StremioClient.shared.fetchSeasonFrench(
            tmdbId: resolvedTmdbId ?? 0,
            season: season,
            apiKey: appState.effectiveTmdbApiKey,
            imdbId: imdbFallback
        )
        if !baseMap.isEmpty {
            frenchEpisodesBySeason[season] = baseMap
        }
        let seasonEps = sortedAllEpisodes.filter { ($0.season ?? 1) == season }
        if !seasonEps.isEmpty {
            let translated = await StremioClient.shared.translateSeasonEpisodesToFrench(episodes: seasonEps, existing: baseMap)
            frenchEpisodesBySeason[season] = translated
        }
    }

    private func loadFrenchSeasonAndNext(_ season: Int) async {
        await loadFrenchSeason(season)
        let seasons = orderedSeasons
        if let idx = seasons.firstIndex(of: season), idx + 1 < seasons.count {
            let nextS = seasons[idx + 1]
            if !loadedFrenchSeasons.contains(nextS) {
                await loadFrenchSeason(nextS)
            }
        }
    }

    private func formatShortTime(_ secs: Double) -> String {
        let total = max(0, Int(secs))
        let m = total / 60
        let s = total % 60
        return String(format: "%d:%02d", m, s)
    }

    private var enrichedPreview: MetaPreview {
        guard let d = detail else { return preview }
        return MetaPreview(
            id: preview.id,
            type: preview.type,
            name: MetaPreview.looksLikeRawID(d.name, id: preview.id) ? preview.name : d.name,
            poster: d.poster ?? preview.poster,
            background: d.background ?? preview.background,
            description: d.description ?? preview.description,
            releaseInfo: d.releaseInfo ?? preview.releaseInfo,
            imdbRating: d.imdbRating ?? preview.imdbRating,
            genres: d.genres ?? preview.genres
        )
    }

    private func launchPlayer(startIndex: Int, resume: Bool, autoPickLanguageStream: Bool = true) {
        let list = playableStreams
        let resolvedOrig = StremioClient.inferOriginalLanguage(
            raw: detail?.original_language,
            country: detail?.country,
            language: detail?.language,
            id: preview.id
        )
        let titleMode = appState.preferredLanguageMode(
            for: enrichedPreview,
            canonicalId: (resolvedStreamBaseId?.hasPrefix("tt") == true ? resolvedStreamBaseId : detail?.imdb_id),
            originalLanguage: resolvedOrig
        )
        guard !list.isEmpty else {
            let voName = StremioClient.originalLanguageLabel(resolvedOrig)
            unavailableLangMessage = (resolvedOrig == "fr")
                ? "Aucun flux VF n'a pu être trouvé pour ce contenu."
                : "Aucun flux VF ni VOSTFR (VO \(voName) sous-titrée français) n'a pu être trouvé pour ce contenu."
            showUnavailableAlert = true
            return
        }
        var chosen = startIndex
        let seriesContId: String? = (preview.type != "movie") ? ((resolvedStreamBaseId?.hasPrefix("tt") == true ? resolvedStreamBaseId : detail?.imdb_id) ?? preview.id) : nil
        if autoPickLanguageStream && startIndex == 0 {
            let langSel = StremioClient.selectStreamForLanguage(list, subtitles: subtitles, mode: titleMode, originalLanguage: resolvedOrig, seriesId: seriesContId)
            if let unavail = langSel.unavailableMessage {
                unavailableLangMessage = unavail
                showUnavailableAlert = true
                return
            }
            chosen = langSel.streamIndex
        }
        let safeIdx = max(0, min(chosen, list.count - 1))
        let localizedAllEpisodes: [VideoEpisode] = sortedAllEpisodes.map { ep in
            guard let fr = frenchEpisode(for: ep) else { return ep }
            let frTitle = (fr.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? fr.name : ep.title
            let frOv = (fr.overview?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? fr.overview : ep.overview
            return VideoEpisode(
                id: ep.id,
                title: frTitle,
                name: frTitle ?? ep.name,
                season: ep.season,
                episode: ep.episode,
                released: ep.released,
                overview: frOv,
                thumbnail: fr.stillURL ?? ep.thumbnail
            )
        }
        let localizedCurrentEp = localizedAllEpisodes.first(where: { $0.id == selectedEpisodeId }) ?? currentEpisodeObj
        let displayTitle: String
        if let ep = localizedCurrentEp {
            displayTitle = "\(detail?.name ?? preview.name) — \(ep.displayTitle)"
        } else {
            displayTitle = detail?.name ?? preview.name
        }
        let genresAll = (detail?.genres ?? preview.genres ?? []).map { $0.lowercased() }
        let isAnim = preview.type.lowercased() == "anime"
            || preview.id.lowercased().hasPrefix("kitsu:")
            || preview.id.lowercased().hasPrefix("mal:")
            || genresAll.contains(where: { $0.contains("anim") })
        activePlayback = PlaybackRequest(
            preview: enrichedPreview,
            streams: list,
            startIndex: safeIdx,
            subtitles: subtitles,
            selectedSubtitle: selectedSubtitle,
            title: displayTitle,
            episodeId: selectedEpisodeId,
            episodeTitle: localizedCurrentEp?.displayTitle,
            allEpisodes: localizedAllEpisodes,
            startAtSeconds: resume ? savedResumeSeconds : 0,
            originalLanguage: resolvedOrig,
            isAnimation: isAnim,
            canonicalContentId: (resolvedStreamBaseId?.hasPrefix("tt") == true ? resolvedStreamBaseId : detail?.imdb_id)
        )
    }

    private func loadAll() async {
        guard let base = appState.activeBaseURL else { return }
        isLoading = true
        errorMessage = nil
        // Tirer immédiatement la dernière position Pinceflix / Nuvio en arrière-plan pour reprendre à la seconde près
        Task { await appState.refreshWatchProgressQuick() }
        var streamLookupId = preview.id

        let baseMeta = (try? await StremioClient.shared.fetchMeta(base: base, type: preview.type, id: preview.id))
            ?? MetaDetail(
                id: preview.id,
                type: preview.type,
                name: preview.name,
                poster: preview.poster,
                background: preview.background,
                description: preview.description,
                releaseInfo: preview.releaseInfo,
                imdbRating: preview.imdbRating,
                genres: preview.genres,
                runtime: nil,
                videos: nil
            )

        var enriched = await StremioClient.shared.enrichFrench(meta: baseMeta, apiKey: appState.effectiveTmdbApiKey)

        // Si fiche issue du carrousel TMDB / Nuvio `tmdb:...` sans épisodes AIOStreams, recharger via IMDb tt...
        if (enriched.detail.videos?.isEmpty ?? true),
           enriched.streamId != preview.id,
           let imdbMeta = try? await StremioClient.shared.fetchMeta(base: base, type: preview.type, id: enriched.streamId) {
            enriched = await StremioClient.shared.enrichFrench(meta: imdbMeta, apiKey: appState.effectiveTmdbApiKey)
        }

        detail = enriched.detail
        resolvedTmdbId = enriched.tmdbId
        streamLookupId = enriched.streamId
        resolvedStreamBaseId = enriched.streamId
        if !StremioClient.isPoisonedAddonTitle(enrichedPreview.name) {
            appState.updateHistoryItemPreview(enrichedPreview)
        }

        let creditsItem = enrichedPreview
        let creditsApiKey = appState.effectiveTmdbApiKey
        let creditsCanon = enriched.streamId
        Task {
            let tb = await TrailerResolver.shared.discover(itemId: creditsCanon, itemType: preview.type, tmdbKey: creditsApiKey)
            await MainActor.run { self.trailerBundle = tb }
        }
        Task {
            let loaded = await StremioClient.shared.fetchCredits(for: creditsItem, apiKey: creditsApiKey, canonicalId: creditsCanon)
            await MainActor.run { self.credits = loaded }
        }
        Task {
            let foundSaga = await StremioClient.shared.fetchSaga(
                for: preview,
                detail: enriched.detail,
                canonicalId: creditsCanon,
                apiKey: creditsApiKey
            )
            await MainActor.run {
                guard let foundSaga else { return }
                let kidsOnly = appState.activeProfileIsKidsMode
                let filtered = foundSaga.items.filter { !kidsOnly || StremioClient.isAllowedInKidsMode($0.toPreview()) }
                if filtered.count >= 2 {
                    self.sagaResult = StremioClient.SagaResult(
                        id: foundSaga.id,
                        name: foundSaga.name,
                        hasStoryOrder: foundSaga.hasStoryOrder,
                        items: filtered
                    )
                }
            }
        }
        Task {
            let seedPreview = MetaPreview(
                id: creditsItem.id,
                type: creditsItem.type,
                name: (enriched.detail.name.isEmpty ? preview.name : enriched.detail.name),
                poster: enriched.detail.poster ?? preview.poster,
                background: enriched.detail.background ?? preview.background,
                description: enriched.detail.description ?? preview.description,
                releaseInfo: enriched.detail.releaseInfo ?? preview.releaseInfo,
                imdbRating: enriched.detail.imdbRating ?? preview.imdbRating,
                genres: enriched.detail.genres ?? preview.genres
            )
            let tmdbRecs = await StremioClient.shared.fetchRecommendations(for: seedPreview, apiKey: creditsApiKey, canonicalId: creditsCanon)
            await MainActor.run {
                let fallbackRecs = tmdbRecs.count < 10 ? appState.relatedRecommendationsFromCatalog(for: seedPreview) : []
                let kidsOnly = appState.activeProfileIsKidsMode
                var seenKeys = Set<String>([preview.uniqueKey, seedPreview.uniqueKey])
                self.similarRecommendations = Array((tmdbRecs + fallbackRecs).filter { m in
                    !appState.isDisliked(m) &&
                        (!kidsOnly || StremioClient.isAllowedInKidsMode(m)) &&
                        seenKeys.insert(m.uniqueKey).inserted
                }.prefix(18))
            }
        }

        let resumeSE = AppState.extractSeasonEpisode(from: autoResumeEpisodeId)

        if let videos = enriched.detail.videos, !videos.isEmpty {
            let seasons = videos.compactMap(\.season)
            let preferredSeason = seasons.filter { $0 > 0 }.min() ?? seasons.min() ?? 1

            // Correspondance par ID exact OU par (saison, épisode) (indispensable quand Nuvio utilise `tmdb:12971:4:13` et AIOStreams `tt0214341:4:13` ou `tt0121220:4:13` !)
            if let resumeEp = autoResumeEpisodeId {
                let match = videos.first(where: { $0.id == resumeEp })
                    ?? resumeSE.flatMap { (s, e) in
                        videos.first(where: { ($0.season ?? 1) == s && ($0.episode ?? 0) == e })
                    }
                if let match {
                    selectedSeason = match.season ?? preferredSeason
                    selectedEpisodeId = match.id
                    await loadFrenchSeasonAndNext(selectedSeason)
                    await loadStreamsAndSubtitles(
                        for: match.id,
                        season: match.season,
                        episode: match.episode,
                        autoPlay: autoPlayOnOpen
                    )
                    return
                } else if let (s, e) = resumeSE {
                    selectedSeason = s
                    let syntheticId = "\(streamLookupId):\(s):\(e)"
                    selectedEpisodeId = syntheticId
                    await loadFrenchSeasonAndNext(selectedSeason)
                    await loadStreamsAndSubtitles(
                        for: syntheticId,
                        season: s,
                        episode: e,
                        autoPlay: autoPlayOnOpen
                    )
                    return
                }
            }

            selectedSeason = preferredSeason
            await loadFrenchSeasonAndNext(selectedSeason)
            let firstSeasonEp = videos
                .filter { ($0.season ?? 1) == preferredSeason }
                .sorted { ($0.episode ?? 0) < ($1.episode ?? 0) }
                .first ?? videos.first

            if let ep = firstSeasonEp {
                selectedEpisodeId = ep.id
                await loadStreamsAndSubtitles(
                    for: ep.id,
                    season: ep.season,
                    episode: ep.episode,
                    autoPlay: autoPlayOnOpen
                )
                return
            }
        }

        // Série sans liste d'épisodes mais ouverte depuis « Reprendre la lecture » (ex. S04E13) : lancer quand même la recherche !
        if let resumeEp = autoResumeEpisodeId, let (s, e) = resumeSE {
            selectedSeason = s
            let target = streamLookupId.hasPrefix("tt") ? "\(streamLookupId):\(s):\(e)" : resumeEp
            selectedEpisodeId = target
            await loadStreamsAndSubtitles(for: target, season: s, episode: e, autoPlay: autoPlayOnOpen)
            return
        }

        await loadStreamsAndSubtitles(for: streamLookupId, autoPlay: autoPlayOnOpen)
    }

    private func retryCurrentStreams() async {
        let ep = currentEpisodeObj
        let se = ep.flatMap { e -> (Int, Int)? in
            guard let s = e.season, let n = e.episode else { return nil }
            return (s, n)
        } ?? AppState.extractSeasonEpisode(from: selectedEpisodeId ?? autoResumeEpisodeId)
        let target = selectedEpisodeId ?? resolvedStreamBaseId ?? detail?.imdb_id ?? preview.id
        await loadStreamsAndSubtitles(for: target, season: se?.0, episode: se?.1, autoPlay: false)
    }

    private func buildStreamCandidates(for targetId: String, season: Int?, episode: Int?) -> [String] {
        var candidates: [String] = []
        func add(_ raw: String?) {
            guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return }
            if !candidates.contains(s) { candidates.append(s) }
        }

        if let s = season, let e = episode {
            // Priorité aux identifiants IMDb `tt...:s:e` (AIOStreams / Torrentio / Comet / MediaFusion), puis IDs alternatifs & TMDB
            if targetId.hasPrefix("tt") { add(targetId) }
            if let baseId = resolvedStreamBaseId, baseId.hasPrefix("tt") { add("\(baseId):\(s):\(e)") }
            if let imdb = detail?.imdb_id, imdb.hasPrefix("tt") { add("\(imdb):\(s):\(e)") }
            if let vidPrefix = detail?.videos?.first?.id.split(separator: ":").first.map(String.init), vidPrefix.hasPrefix("tt") {
                add("\(vidPrefix):\(s):\(e)")
            }
            add(targetId)
            if let baseId = resolvedStreamBaseId { add("\(baseId):\(s):\(e)") }
            add("\(preview.id):\(s):\(e)")
            add(autoResumeEpisodeId)
        } else {
            if let baseId = resolvedStreamBaseId, baseId.hasPrefix("tt") { add(baseId) }
            if let imdb = detail?.imdb_id, imdb.hasPrefix("tt") { add(imdb) }
            add(targetId)
            add(resolvedStreamBaseId)
            add(preview.id)
        }
        return candidates
    }

    private func launchTrailer() {
        guard !isLoadingTrailer else { return }
        trailerErrorMsg = nil
        isLoadingTrailer = true
        Task {
            let lookupId = resolvedStreamBaseId ?? detail?.imdb_id ?? detail?.id ?? preview.id
            let tb: TrailerBundle
            if let cached = trailerBundle, cached.hasAny {
                tb = cached
            } else {
                tb = await TrailerResolver.shared.discover(itemId: lookupId, itemType: preview.type, tmdbKey: appState.effectiveTmdbApiKey)
                await MainActor.run { self.trailerBundle = tb }
            }
            await MainActor.run {
                self.isLoadingTrailer = false
                guard tb.hasAny else {
                    self.trailerErrorMsg = "Aucune bande-annonce disponible pour ce titre."
                    return
                }
                let prefLang = appState.preferredLanguageMode(for: preview, canonicalId: lookupId)
                var ordered: [ResolvedTrailerTrack] = []
                if prefLang == .vostfr {
                    if let vo = tb.vo { ordered.append(vo) }
                    if let vf = tb.vf { ordered.append(vf) }
                } else {
                    if let vf = tb.vf { ordered.append(vf) }
                    if let vo = tb.vo { ordered.append(vo) }
                }
                guard let primary = ordered.first else { return }
                let trailerStreams: [StremioStream] = ordered.map { tr in
                    StremioStream(
                        name: "Bande-annonce \(tr.langTag)",
                        title: "\(enrichedPreview.name) — Bande-annonce \(tr.langTag)",
                        description: tr.langTag == "VF" ? "Version Française (VF)" : "Version Originale (VO)",
                        url: tr.hlsUrl
                    )
                }
                var seenSubUrls = Set<String>()
                let capSubs = ordered.flatMap(\.captions).filter { seenSubUrls.insert($0.url).inserted }
                let chosenSub = capSubs.first(where: \.isFrench) ?? capSubs.first
                self.activePlayback = PlaybackRequest(
                    preview: enrichedPreview,
                    streams: trailerStreams,
                    startIndex: 0,
                    subtitles: capSubs,
                    selectedSubtitle: chosenSub,
                    title: "\(enrichedPreview.name) — Bande-annonce (\(primary.langTag))",
                    episodeId: nil,
                    episodeTitle: primary.langTag == "VF" ? "Version Française" : "Version Originale",
                    allEpisodes: [],
                    startAtSeconds: 0,
                    originalLanguage: detail?.original_language,
                    isAnimation: false,
                    canonicalContentId: lookupId,
                    isLiveTv: false,
                    isTrailer: true
                )
            }
        }
    }

    private func loadStreamsAndSubtitles(for targetId: String, season: Int? = nil, episode: Int? = nil, autoPlay: Bool = false) async {
        guard let base = appState.activeBaseURL else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let se = (season != nil && episode != nil)
            ? (season!, episode!)
            : AppState.extractSeasonEpisode(from: targetId)
        let candidates = buildStreamCandidates(for: targetId, season: se?.0, episode: se?.1)
        let streamType = (preview.type == "movie") ? "movie" : "series"
        if appState.autoReadSubtitles {
            SubtitleVoiceController.warmUpNeuralServer()
        }

        // Parallélisation complète : sous-titres récupérés EN MÊME TEMPS que les flux (gain 1 à 2 s au démarrage !)
        let initialSubTarget = candidates.first(where: { $0.hasPrefix("tt") }) ?? candidates.first ?? targetId
        async let initialSubsTask: [StremioSubtitle] = (try? await StremioClient.shared.fetchSubtitles(base: base, type: streamType, id: initialSubTarget)) ?? []

        var foundStreams: [StremioStream] = []
        var winningId = candidates.first ?? targetId
        var lastError: String?

        for cand in candidates {
            do {
                let res = try await StremioClient.shared.fetchStreams(base: base, type: streamType, id: cand)
                if !res.isEmpty {
                    foundStreams = res
                    winningId = cand
                    break
                }
            } catch {
                lastError = error.localizedDescription
            }
        }

        var subs = await initialSubsTask
        let subTarget = winningId.hasPrefix("tt")
            ? winningId
            : (candidates.first(where: { $0.hasPrefix("tt") }) ?? winningId)
        if subs.isEmpty && subTarget != initialSubTarget {
            subs = (try? await StremioClient.shared.fetchSubtitles(base: base, type: streamType, id: subTarget)) ?? []
        }
        subtitles = subs
        selectedSubtitle = subs.first(where: \.isFrench) ?? subs.first

        let resolvedOrig = StremioClient.inferOriginalLanguage(
            raw: detail?.original_language,
            country: detail?.country,
            language: detail?.language,
            id: preview.id
        )
        let titleMode = appState.preferredLanguageMode(
            for: enrichedPreview,
            canonicalId: (resolvedStreamBaseId?.hasPrefix("tt") == true ? resolvedStreamBaseId : detail?.imdb_id),
            originalLanguage: resolvedOrig
        )
        let screenCaps = StremioClient.DisplayScreenCapabilities.detect()
        let epObjForFilter = currentEpisodeObj
        let epTitleForFilter = epObjForFilter.flatMap { ep in
            frenchEpisode(for: ep)?.name ?? ep.title ?? ep.name
        }
        let seasonPeersForFilter = epObjForFilter.map { ep in
            sortedAllEpisodes.filter { ($0.season ?? 1) == (ep.season ?? 1) }
        } ?? []
        let mediaYearInt = StremioClient.extractYearInt(from: detail?.releaseInfo ?? preview.releaseInfo)
        let seriesContId: String? = (preview.type != "movie") ? ((resolvedStreamBaseId?.hasPrefix("tt") == true ? resolvedStreamBaseId : detail?.imdb_id) ?? preview.id) : nil
        let matchedStreams = StremioClient.filterAndSortStreamsForEpisode(
            foundStreams,
            targetSeason: epObjForFilter?.season,
            targetEpisode: epObjForFilter?.episode,
            targetTitle: epTitleForFilter,
            seasonPeers: seasonPeersForFilter,
            preferredMode: titleMode,
            originalLanguage: resolvedOrig,
            subtitles: subs,
            screenCaps: screenCaps,
            adaptToScreen: appState.adaptToScreen,
            hideIncompatibleQuality: appState.hideIncompatibleQuality,
            maxQualityPref: appState.maxQualityPref,
            mediaTitle: detail?.name ?? preview.name,
            mediaType: preview.type,
            mediaYear: mediaYearInt,
            originalTitle: (detail?.name != preview.name) ? preview.name : nil,
            seriesId: seriesContId
        )
        let verifiedStreams = await StremioClient.shared.filterHealthyStreamsRealtime(
            matchedStreams,
            isLiveTv: false,
            maxProbe: 8
        )
        streams = verifiedStreams
        if verifiedStreams.isEmpty, let lastError {
            errorMessage = lastError
        }
        let langSel = StremioClient.selectStreamForLanguage(playableStreams, subtitles: subs, mode: titleMode, originalLanguage: resolvedOrig, seriesId: seriesContId)
        unavailableLangMessage = langSel.unavailableMessage

        let wantLaunch = autoPlay || pendingLaunchAfterLoad
        pendingLaunchAfterLoad = false
        // Pré-résolution directe AllDebrid CDN avant le clic Lecture (démarrage Direct Play instantané style Nuvio)
        if !wantLaunch, !playableStreams.isEmpty {
            var topURLs: [URL] = []
            if langSel.streamIndex < playableStreams.count, let u = playableStreams[langSel.streamIndex].playableURL {
                topURLs.append(u)
            }
            if let first = playableStreams.first?.playableURL, !topURLs.contains(first) {
                topURLs.append(first)
            }
            if !topURLs.isEmpty {
                StremioClient.shared.preResolveDirectURLs(topURLs)
            }
        }
        if wantLaunch {
            if langSel.unavailableMessage != nil {
                showUnavailableAlert = true
            } else if !playableStreams.isEmpty {
                launchPlayer(startIndex: 0, resume: savedResumeSeconds >= 5)
            }
        }
    }
}

private extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

struct PlayerScreen: View {
    @EnvironmentObject var appState: AppState
    let request: PlaybackRequest

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
    @StateObject private var vlc = VLCPlayerController()
    @StateObject private var subtitleController = SubtitleVoiceController()

    @State private var activeStreams: [StremioStream] = []
    @State private var activeSubtitles: [StremioSubtitle] = []
    @State private var activeSelectedSub: StremioSubtitle?
    @State private var activeEpisodeId: String?
    @State private var activeEpisodeTitle: String?
    @State private var activeTitle: String = ""
    @State private var activeLanguageMode: PlaybackLanguageMode = .vf
    @State private var activeAudioDescMode: Bool = false
    @State private var isSearchingAudioDesc: Bool = false
    @State private var pendingAdAudioIndex: Int? = nil

    @State private var currentIndex: Int = 0
    @State private var triedCount: Int = 0
    @State private var failedSourceIndices: Set<Int> = []
    @State private var lastRequestedStartSec: Double = 0
    @State private var statusMessage: String = ""
    @State private var langToastText: String = ""
    @State private var langToastTask: Task<Void, Never>?
    @State private var lastHudHiddenAt: Date = .distantPast
    @State private var showSourcesSheet = false
    @State private var showAvSheet = false
    @State private var showWatchPartySheet = false
    @State private var avSheetFallbackNotice: String? = nil
    @State private var userManuallyPickedSubtitle = false
    @State private var triedAutoStreamSwitchModes: Set<PlaybackLanguageMode> = []
    @State private var showControls = true
    @State private var failoverTask: Task<Void, Never>?
    @State private var hideControlsTask: Task<Void, Never>?
    @State private var subExtractTask: Task<Void, Never>?
    @State private var lastProgressSavedAt: Date = .distantPast
    @State private var seekFlashDelta: Int = 0
    @State private var seekFlashHideTask: Task<Void, Never>?
    @State private var isHoldSpeedActive: Bool = false
    @State private var seekPreviewSeconds: Double? = nil
    @State private var seekPreviewHideTask: Task<Void, Never>?
    @State private var isDraggingSlider: Bool = false
    @StateObject private var scrubPreviewExtractor = VideoFramePreviewExtractor()
    @State private var apiSkipSegments: [SkipSegment] = []
    @State private var dismissedSkipIds: Set<String> = []
    @State private var skipLoadTask: Task<Void, Never>?
    @State private var showNextEpisodeCard: Bool = false
    @State private var isLoadingNextEpisode: Bool = false
    @State private var nextEpisodeTransitionGuardUntil: Date = .distantPast
    @State private var playedEpisodeUrls: [String: String] = [:]

    private var isFrenchOriginalContent: Bool {
        StremioClient.isFrenchOriginalIso(request.originalLanguage)
    }
    @State private var isEpisodeEndedScreen: Bool = false
    @State private var hasQueuedNextEpisode: Bool = false
    @State private var nextEpisodeCountdown: Int = 10
    @State private var nextEpisodeCountdownTask: Task<Void, Never>?
    @State private var translatedNextEp: VideoEpisode? = nil
    @State private var dismissedEndCard: Bool = false
    @State private var showEndSuggestions: Bool = false
    @State private var endSuggestions: [MetaPreview] = []
    // État exclusif Mode Box TV OQEE / Freebox Pop (Photo 1 tiroir gauche, Photo 2 programmes à venir, Photo 3 HUD minimaliste) — 0 impact streaming !
    @State private var currentLiveTvChannel: TvChannelItem? = nil
    @State private var showTvEpgDrawer: Bool = false
    @State private var tvDrawerTab: String = "all" // "all" = Toutes les chaînes FR, "favs" = Favoris
    @State private var tvDrawerHighlightedIdx: Int = 0
    @State private var tvDrawerProgramStripOpen: Bool = false
    @State private var tvDrawerProgramIdx: Int = 0
    @State private var showTvProgramInfo: Bool = false
    @State private var tvTimeshiftOffsetSec: Int = 0
    @State private var tvLiveClockLabel: String = ""
    @State private var tvClockTask: Task<Void, Never>? = nil
    #if os(tvOS)
    @FocusState private var hiddenRemoteFocus: Bool
    @FocusState private var playButtonFocused: Bool
    @FocusState private var skipButtonFocused: Bool
    @FocusState private var nextEpButtonFocused: Bool
    @FocusState private var tvDrawerRemoteFocused: Bool
    #endif

    private var combinedSkipSegments: [SkipSegment] {
        SkipSegmentService.shared.mergeSegments(primary: apiSkipSegments, secondary: vlc.chapterSkipSegments)
    }

    /// Bouton cliquable actif (« Passer l'intro », « Passer le récap », « Passer l'outro ») — JAMAIS de saut automatique.
    private var activeSkipSegment: SkipSegment? {
        let t = vlc.currentTimeSeconds
        guard t >= 0.5 else { return nil }
        return combinedSkipSegments.first { seg in
            !dismissedSkipIds.contains(seg.id)
                && t >= seg.startSeconds
                && t < max(seg.startSeconds + 2.0, seg.endSeconds - 1.5)
        }
    }

    // MARK: - Panneaux overlay intégrés au lecteur (remplacent .sheet tvOS -> zéro écran noir, zéro fiche série derrière)
    @ViewBuilder
    private var avSettingsOverlay: some View {
        ZStack {
            Color(red: 0.04, green: 0.04, blue: 0.07)
                .opacity(0.93)
                .ignoresSafeArea()

            VStack(spacing: isPlayerTV ? 22 : 14) {
                // En-tête du panneau
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Audio et sous-titres")
                            .font(isPlayerTV ? .title2.bold() : .headline.bold())
                            .foregroundStyle(.white)
                        Text(activeTitle)
                            .font(isPlayerTV ? .callout : .caption)
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        avSheetFallbackNotice = nil
                        withAnimation(.easeOut(duration: 0.16)) { showAvSheet = false }
                    } label: {
                        Label("Fermer", systemImage: "xmark")
                            .font(isPlayerTV ? .callout.bold() : .subheadline.bold())
                    }
                    #if os(tvOS)
                    .buttonStyle(PirateFlixFocusPillButtonStyle(
                        isSelected: false,
                        horizontalPadding: 24,
                        verticalPadding: 12
                    ))
                    #else
                    .buttonStyle(.borderedProminent)
                    .tint(Color.white.opacity(0.18))
                    #endif
                }
                .padding(.horizontal, isPlayerTV ? 48 : 20)
                .padding(.top, isPlayerTV ? 36 : 18)

                if let notice = avSheetFallbackNotice {
                    Text(notice)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, isPlayerTV ? 48 : 20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                #if os(tvOS)
                HStack(alignment: .top, spacing: 36) {
                    ScrollView {
                        avAudioColumn
                            .padding(.vertical, 8)
                            .padding(.horizontal, 10)
                    }
                    .frame(maxWidth: .infinity)
                    .focusSection()

                    ScrollView {
                        avSubtitlesColumn
                            .padding(.vertical, 8)
                            .padding(.horizontal, 10)
                    }
                    .frame(maxWidth: .infinity)
                    .focusSection()
                }
                .padding(.horizontal, 40)
                .padding(.bottom, 32)
                #else
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        avAudioColumn
                        avSubtitlesColumn
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 28)
                }
                #endif
            }
        }
    }

    @ViewBuilder
    private var avAudioColumn: some View {
        VStack(alignment: .leading, spacing: isPlayerTV ? 14 : 10) {
            Text("MODE RAPIDE")
                .font(.caption.weight(.black))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.55))

            Button {
                avSheetFallbackNotice = nil
                withAnimation(.easeOut(duration: 0.16)) { showAvSheet = false }
                applyPlayerLanguageMode(.vostfr, showToast: true, allowStreamFallback: true)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("VOSTFR — Version Originale + ST FR")
                            .font(isPlayerTV ? .callout.bold() : .subheadline.bold())
                        Text("Vraie VO + sous-titres FR lus par VoiceOver")
                            .font(.caption)
                            .opacity(0.75)
                    }
                    Spacer()
                    if activeLanguageMode == .vostfr {
                        Image(systemName: "checkmark.circle.fill")
                    }
                }
            }
            .buttonStyle(PirateFlixFocusRowButtonStyle(isSelected: activeLanguageMode == .vostfr))

            Button {
                avSheetFallbackNotice = nil
                withAnimation(.easeOut(duration: 0.16)) { showAvSheet = false }
                applyPlayerLanguageMode(.vf, showToast: true, allowStreamFallback: true)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("VF — Français")
                            .font(isPlayerTV ? .callout.bold() : .subheadline.bold())
                        Text("Audio français • Sous-titres coupés")
                            .font(.caption)
                            .opacity(0.75)
                    }
                    Spacer()
                    if activeLanguageMode == .vf {
                        Image(systemName: "checkmark.circle.fill")
                    }
                }
            }
            .buttonStyle(PirateFlixFocusRowButtonStyle(isSelected: activeLanguageMode == .vf))

            Text("PISTES AUDIO DU FLUX (\(vlc.audioTracks.count))")
                .font(.caption.weight(.black))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.55))
                .padding(.top, 8)

            if vlc.audioTracks.isEmpty {
                Text("Chargement des pistes audio...")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            } else {
                ForEach(vlc.audioTracks) { track in
                    let isCur = vlc.currentAudioTrackId == track.id
                    Button {
                        vlc.selectAudioTrack(track.id)
                        avSheetFallbackNotice = nil
                        withAnimation(.easeOut(duration: 0.16)) { showAvSheet = false }
                        presentLangToast("Audio : \(track.name)")
                    } label: {
                        HStack {
                            Text(track.name)
                                .font(isPlayerTV ? .callout.weight(.semibold) : .subheadline)
                            Spacer()
                            if isCur {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                    .buttonStyle(PirateFlixFocusRowButtonStyle(isSelected: isCur))
                }
            }

            if activeStreams.count > 1 {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        showAvSheet = false
                        showSourcesSheet = true
                    }
                } label: {
                    HStack {
                        Label("Changer de source (\(activeStreams.count) disponibles)", systemImage: "slider.horizontal.3")
                            .font(isPlayerTV ? .callout.bold() : .subheadline.bold())
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                }
                .buttonStyle(PirateFlixFocusRowButtonStyle(isSelected: false))
                .padding(.top, 6)
            }
        }
    }

    @ViewBuilder
    private var avSubtitlesColumn: some View {
        VStack(alignment: .leading, spacing: isPlayerTV ? 14 : 10) {
            Text("SOUS-TITRES & VOICEOVER")
                .font(.caption.weight(.black))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.55))

            // Lecture vocale Voix HD / VoiceOver (1 clic)
            Button {
                let next = !subtitleController.isReadingEnabled
                subtitleController.isReadingEnabled = next
                if next {
                    subtitleController.resetSpokenTracking()
                } else {
                    subtitleController.stopSpeaking()
                }
                appState.autoReadSubtitles = next
                appState.saveAccessibilitySettings()
                presentLangToast(next ? "Lecture vocale ST : ON" : "Lecture vocale ST : OFF")
            } label: {
                HStack {
                    Label(
                        subtitleController.isReadingEnabled ? "Voix sous-titres : Activée" : "Voix sous-titres : Désactivée",
                        systemImage: subtitleController.isReadingEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill"
                    )
                    .font(isPlayerTV ? .callout.bold() : .subheadline.bold())
                    Spacer()
                    Text(subtitleController.isReadingEnabled ? "ON" : "OFF")
                        .font(.caption.bold())
                }
            }
            .buttonStyle(PirateFlixFocusRowButtonStyle(
                isSelected: subtitleController.isReadingEnabled,
                accentColor: Color.green.opacity(0.82)
            ))

            if appState.subtitleReadMode == .neural {
                let curVoiceOpt = NeuralFrenchVoiceOption.all.first(where: { $0.id == appState.neuralTtsVoice }) ?? NeuralFrenchVoiceOption.all[0]
                Button {
                    let all = NeuralFrenchVoiceOption.all
                    let idx = all.firstIndex(where: { $0.id == appState.neuralTtsVoice }) ?? 0
                    let nextOpt = all[(idx + 1) % all.count]
                    appState.neuralTtsVoice = nextOpt.id
                    appState.saveAccessibilitySettings()
                    subtitleController.configure(
                        enabled: subtitleController.isReadingEnabled,
                        mode: appState.subtitleReadMode,
                        rate: appState.subtitleSpeechRate,
                        offset: subtitleController.timeOffset,
                        neuralVoice: appState.neuralTtsVoice,
                        neuralVolume: appState.neuralTtsVolume,
                        neuralRate: appState.neuralTtsRate
                    )
                    presentLangToast("Voix HD : \(nextOpt.label.components(separatedBy: "—").first?.trimmingCharacters(in: .whitespaces) ?? nextOpt.label)")
                } label: {
                    HStack {
                        Text("Voix HD : \(curVoiceOpt.label.components(separatedBy: "—").first?.trimmingCharacters(in: .whitespaces) ?? "Henri")")
                            .font(isPlayerTV ? .callout.weight(.semibold) : .subheadline.weight(.semibold))
                        Spacer()
                        Text("Changer ›")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .buttonStyle(PirateFlixFocusRowButtonStyle(isSelected: false))

                Text("VOLUME VOIX / ANIMÉ : \(Int((appState.neuralTtsVolume * 100).rounded())) %")
                    .font(.caption.weight(.black))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.top, 4)

                HStack(spacing: isPlayerTV ? 8 : 5) {
                    ForEach([Float(0.30), Float(0.50), Float(0.65), Float(0.85), Float(1.00), Float(1.25)], id: \.self) { v in
                        let sel = abs(appState.neuralTtsVolume - v) < 0.04
                        Button("\(Int((v * 100).rounded()))%") {
                            appState.neuralTtsVolume = v
                            appState.saveAccessibilitySettings()
                            subtitleController.applyNeuralVolume(v)
                            presentLangToast("Volume voix : \(Int((v * 100).rounded())) %")
                        }
                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: sel, horizontalPadding: isPlayerTV ? 12 : 8, verticalPadding: 6))
                    }
                }

                Text("VITESSE VOIX HD : \(String(format: "%.2fx", appState.neuralTtsRate))")
                    .font(.caption.weight(.black))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.top, 4)

                HStack(spacing: isPlayerTV ? 8 : 5) {
                    ForEach([Float(0.85), Float(1.00), Float(1.15), Float(1.30), Float(1.50)], id: \.self) { rt in
                        let sel = abs(appState.neuralTtsRate - rt) < 0.03
                        Button(String(format: "%.2fx", rt)) {
                            appState.neuralTtsRate = rt
                            appState.saveAccessibilitySettings()
                            subtitleController.configure(
                                enabled: subtitleController.isReadingEnabled,
                                mode: appState.subtitleReadMode,
                                rate: appState.subtitleSpeechRate,
                                offset: subtitleController.timeOffset,
                                neuralVoice: appState.neuralTtsVoice,
                                neuralVolume: appState.neuralTtsVolume,
                                neuralRate: appState.neuralTtsRate
                            )
                            presentLangToast("Vitesse voix : \(String(format: "%.2fx", rt))")
                        }
                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: sel, horizontalPadding: isPlayerTV ? 12 : 8, verticalPadding: 6))
                    }
                }
            }

            // Opacité de l'arrière-plan des sous-titres (0 % = transparent par défaut)
            VStack(alignment: .leading, spacing: 8) {
                Text("ARRIÈRE-PLAN DES SOUS-TITRES (\(Int((appState.subtitleBackgroundOpacity * 100).rounded())) %)")
                    .font(.caption.weight(.black))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.55))

                HStack(spacing: isPlayerTV ? 10 : 6) {
                    ForEach([(0.0, "0 %"), (0.25, "25 %"), (0.50, "50 %"), (0.75, "75 %"), (0.90, "90 %")], id: \.0) { val, label in
                        let selected = abs(appState.subtitleBackgroundOpacity - val) < 0.05
                        Button {
                            appState.subtitleBackgroundOpacity = val
                            appState.saveAccessibilitySettings()
                            presentLangToast(val < 0.01 ? "Fond sous-titres : Aucun (0 %)" : "Fond sous-titres : \(label)")
                        } label: {
                            Text(label)
                                .font(isPlayerTV ? .callout.bold() : .caption.bold())
                        }
                        .buttonStyle(PirateFlixFocusPillButtonStyle(
                            isSelected: selected,
                            cornerRadius: 12,
                            horizontalPadding: isPlayerTV ? 18 : 12,
                            verticalPadding: isPlayerTV ? 10 : 8
                        ))
                    }
                }
            }
            .padding(.top, 4)

            // Opacité du texte des sous-titres (100 % par défaut)
            VStack(alignment: .leading, spacing: 8) {
                Text("OPACITÉ DES SOUS-TITRES (\(Int((appState.subtitleTextOpacity * 100).rounded())) %)")
                    .font(.caption.weight(.black))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.55))

                HStack(spacing: isPlayerTV ? 10 : 6) {
                    ForEach([(1.0, "100 %"), (0.85, "85 %"), (0.70, "70 %"), (0.55, "55 %")], id: \.0) { val, label in
                        let selected = abs(appState.subtitleTextOpacity - val) < 0.05
                        Button {
                            appState.subtitleTextOpacity = val
                            appState.saveAccessibilitySettings()
                        } label: {
                            Text(label)
                                .font(isPlayerTV ? .callout.bold() : .caption.bold())
                        }
                        .buttonStyle(PirateFlixFocusPillButtonStyle(
                            isSelected: selected,
                            cornerRadius: 12,
                            horizontalPadding: isPlayerTV ? 16 : 10,
                            verticalPadding: isPlayerTV ? 10 : 8
                        ))
                    }
                }
            }

            // Taille des sous-titres
            VStack(alignment: .leading, spacing: 8) {
                Text("TAILLE DES SOUS-TITRES")
                    .font(.caption.weight(.black))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.55))

                HStack(spacing: isPlayerTV ? 8 : 5) {
                    ForEach([(0.85, "Petit"), (1.0, "Std"), (1.15, "Grand"), (1.35, "XL"), (1.6, "Géant")], id: \.0) { val, label in
                        let selected = abs(appState.subtitleFontScale - val) < 0.05
                        Button {
                            appState.subtitleFontScale = val
                            appState.saveAccessibilitySettings()
                        } label: {
                            Text(label)
                                .font(isPlayerTV ? .callout.bold() : .caption.bold())
                        }
                        .buttonStyle(PirateFlixFocusPillButtonStyle(
                            isSelected: selected,
                            cornerRadius: 12,
                            horizontalPadding: isPlayerTV ? 14 : 9,
                            verticalPadding: isPlayerTV ? 10 : 8
                        ))
                    }
                }
            }

            // Décalage sous-titres
            VStack(alignment: .leading, spacing: 8) {
                Text("DÉCALAGE SOUS-TITRES (\(String(format: "%+.1fs", subtitleController.timeOffset)))")
                    .font(.caption.weight(.black))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.55))

                HStack(spacing: isPlayerTV ? 10 : 6) {
                    ForEach([-1.0, -0.5, 0.0, 0.5, 1.0], id: \.self) { delta in
                        Button {
                            subtitleController.timeOffset = delta == 0 ? 0 : (subtitleController.timeOffset + delta)
                        } label: {
                            Text(delta == 0 ? "0s" : String(format: "%+.1fs", delta))
                                .font(isPlayerTV ? .callout.bold() : .caption.bold())
                        }
                        .buttonStyle(PirateFlixFocusPillButtonStyle(
                            isSelected: delta == 0 && abs(subtitleController.timeOffset) < 0.05,
                            cornerRadius: 12,
                            horizontalPadding: isPlayerTV ? 16 : 10,
                            verticalPadding: isPlayerTV ? 10 : 8
                        ))
                    }
                }
            }

            // Choix de la piste sous-titres
            Text("PISTES SOUS-TITRES")
                .font(.caption.weight(.black))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.55))
                .padding(.top, 6)

            let subsOff = subtitleController.cuesCount == 0 && vlc.currentEmbeddedSubId < 0
            Button {
                userManuallyPickedSubtitle = true
                activeSelectedSub = nil
                vlc.disableEmbeddedSubtitles()
                subtitleController.isReadingEnabled = false
                subtitleController.clearSubtitles()
                avSheetFallbackNotice = nil
                withAnimation(.easeOut(duration: 0.16)) { showAvSheet = false }
                presentLangToast("Sous-titres désactivés")
            } label: {
                HStack {
                    Text("Désactivés")
                        .font(isPlayerTV ? .callout.weight(.semibold) : .subheadline)
                    Spacer()
                    if subsOff { Image(systemName: "checkmark") }
                }
            }
            .buttonStyle(PirateFlixFocusRowButtonStyle(isSelected: subsOff))

            ForEach(subtitleController.nativeMKVTracks) { mkvSub in
                let isCur = subtitleController.selectedNativeMKVTrackNumber == mkvSub.trackNumber
                Button {
                    userManuallyPickedSubtitle = true
                    activeSelectedSub = nil
                    vlc.disableEmbeddedSubtitles()
                    subtitleController.isReadingEnabled = appState.autoReadSubtitles
                    subtitleController.selectNativeMKVTrack(mkvSub.trackNumber)
                    avSheetFallbackNotice = nil
                    withAnimation(.easeOut(duration: 0.16)) { showAvSheet = false }
                    presentLangToast("ST MKV : \(mkvSub.displayLabel)")
                } label: {
                    HStack {
                        Text("\(mkvSub.displayLabel) (MKV intégré)")
                            .font(isPlayerTV ? .callout.weight(.semibold) : .subheadline)
                        Spacer()
                        if isCur { Image(systemName: "checkmark") }
                    }
                }
                .buttonStyle(PirateFlixFocusRowButtonStyle(isSelected: isCur))
            }

            ForEach(Array(activeSubtitles.filter(\.isFrench).prefix(6).enumerated()), id: \.offset) { idx, extSub in
                let isCur = activeSelectedSub?.url == extSub.url
                Button {
                    userManuallyPickedSubtitle = true
                    activeSelectedSub = extSub
                    vlc.disableEmbeddedSubtitles()
                    subtitleController.isReadingEnabled = appState.autoReadSubtitles
                    Task { await subtitleController.load(from: extSub.url, isGrowingVTT: extSub.id.hasPrefix("mkv_")) }
                    avSheetFallbackNotice = nil
                    withAnimation(.easeOut(duration: 0.16)) { showAvSheet = false }
                    presentLangToast("ST externe : Français #\(idx + 1)")
                } label: {
                    HStack {
                        Text("Français #\(idx + 1) (OpenSubtitles)")
                            .font(isPlayerTV ? .callout.weight(.semibold) : .subheadline)
                        Spacer()
                        if isCur { Image(systemName: "checkmark") }
                    }
                }
                .buttonStyle(PirateFlixFocusRowButtonStyle(isSelected: isCur))
            }
        }
    }

    @ViewBuilder
    private var sourcesOverlay: some View {
        ZStack {
            Color(red: 0.04, green: 0.04, blue: 0.07)
                .opacity(0.94)
                .ignoresSafeArea()

            VStack(spacing: isPlayerTV ? 20 : 12) {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Sources (\(activeStreams.count))")
                            .font(isPlayerTV ? .title2.bold() : .headline.bold())
                            .foregroundStyle(.white)
                        Text(activeTitle)
                            .font(isPlayerTV ? .callout : .caption)
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }
                    Spacer()
                    if request.isLiveTv && !activeStreams.isEmpty {
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) { showSourcesSheet = false }
                            let idx = min(currentIndex, activeStreams.count - 1)
                            playSource(at: max(0, idx), resetAttempts: true, startAt: 0)
                        } label: {
                            Label("Relancer", systemImage: "arrow.clockwise")
                                .font(isPlayerTV ? .callout.bold() : .subheadline.bold())
                        }
                        #if os(tvOS)
                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 18, verticalPadding: 12))
                        #else
                        .buttonStyle(.borderedProminent)
                        .tint(Color.white.opacity(0.22))
                        #endif
                    }
                    if activeStreams.count > 1 {
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) { showSourcesSheet = false }
                            switchToNextSource(manual: true)
                        } label: {
                            Label("Flux suivant", systemImage: "forward.end.fill")
                                .font(isPlayerTV ? .callout.bold() : .subheadline.bold())
                        }
                        #if os(tvOS)
                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: true, horizontalPadding: 22, verticalPadding: 12))
                        #else
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        #endif
                    }
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) { showSourcesSheet = false }
                    } label: {
                        Label("Fermer", systemImage: "xmark")
                            .font(isPlayerTV ? .callout.bold() : .subheadline.bold())
                    }
                    #if os(tvOS)
                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 22, verticalPadding: 12))
                    #else
                    .buttonStyle(.borderedProminent)
                    .tint(Color.white.opacity(0.18))
                    #endif
                }
                .padding(.horizontal, isPlayerTV ? 48 : 20)
                .padding(.top, isPlayerTV ? 36 : 18)

                ScrollView {
                    let screenCaps = StremioClient.DisplayScreenCapabilities.detect()
                    LazyVStack(spacing: isPlayerTV ? 12 : 8) {
                        ForEach(Array(activeStreams.enumerated()), id: \.element.id) { idx, stream in
                            let isCur = idx == currentIndex
                            let isLast = !request.isLiveTv && appState.isLastUsedStream(stream, for: request.preview, canonicalId: request.canonicalContentId)
                            let qa = !request.isLiveTv ? StremioClient.analyzeStreamQuality(stream, caps: screenCaps, adaptToScreen: appState.adaptToScreen, maxQualityPref: appState.maxQualityPref) : nil
                            Button {
                                withAnimation(.easeOut(duration: 0.16)) { showSourcesSheet = false }
                                playSource(at: idx, resetAttempts: true, startAt: vlc.currentTimeSeconds)
                            } label: {
                                HStack(spacing: 14) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 8) {
                                            Text("#\(idx + 1) • \(stream.displayName)")
                                                .font(isPlayerTV ? .callout.bold() : .subheadline.bold())
                                            if isLast {
                                                Text("✓ Dernière utilisée")
                                                    .font(.caption2.bold())
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2)
                                                    .background(Color.green.opacity(0.25))
                                                    .foregroundStyle(Color(red: 0.53, green: 0.94, blue: 0.67))
                                                    .clipShape(Capsule())
                                            }
                                            if let reason = qa?.incompatibleReason {
                                                Text("⚠ \(reason)")
                                                    .font(.caption2.bold())
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2)
                                                    .background(Color.orange.opacity(0.25))
                                                    .foregroundStyle(.orange)
                                                    .clipShape(Capsule())
                                            }
                                        }
                                        if !stream.displayDetails.isEmpty {
                                            Text(stream.displayDetails)
                                                .font(.caption)
                                                .opacity(0.75)
                                                .lineLimit(2)
                                        }
                                    }
                                    Spacer()
                                    if isCur {
                                        Image(systemName: "play.circle.fill")
                                            .font(.title3)
                                    }
                                }
                            }
                            .buttonStyle(PirateFlixFocusRowButtonStyle(isSelected: isCur))
                        }
                    }
                    .padding(.horizontal, isPlayerTV ? 48 : 20)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    private var nextEpisode: VideoEpisode? {
        guard let epId = activeEpisodeId,
              let idx = request.allEpisodes.firstIndex(where: { $0.id == epId }),
              idx + 1 < request.allEpisodes.count else { return nil }
        return request.allEpisodes[idx + 1]
    }

    private var currentPreviewStreamUrl: URL? {
        guard currentIndex >= 0, currentIndex < activeStreams.count,
              let rawUrl = activeStreams[currentIndex].playableURL else { return nil }
        return (request.isLiveTv || request.isTrailer) ? rawUrl : StremioClient.shared.cachedDirectURL(for: rawUrl)
    }

    private var currentPreviewThumbUrl: String? {
        request.allEpisodes.first(where: { $0.id == activeEpisodeId })?.thumbnail ?? request.preview.background ?? request.preview.poster
    }

    var body: some View {
        ZStack {
            VLCVideoSurface(controller: vlc)
                .ignoresSafeArea()
                .accessibilityHidden(true)
                #if os(tvOS)
                .overlay(alignment: .topLeading) {
                    // Cible focus invisible 1x1 px + capteur UIKit transparent quand le HUD est masqué :
                    // ZÉRO écran blanc, et Clic central / Haut / Bas / Play-Pause / Menu réaffichent instantanément le HUD !
                    if !showControls && !showAvSheet && !showSourcesSheet && !showTvEpgDrawer {
                        ZStack(alignment: .topLeading) {
                            TVRemoteHiddenCatcher(
                                onShowHud: {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        showControls = true
                                    }
                                    scheduleAutoHideControls()
                                },
                                onPlayPause: {
                                    let nowPlaying = vlc.togglePlayPause()
                                    if !nowPlaying { subtitleController.stopSpeaking() }
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        showControls = true
                                    }
                                    scheduleAutoHideControls()
                                },
                                onSeek: { delta in
                                    triggerDoubleTapSeek(delta)
                                },
                                onHoldSpeedChanged: { active in
                                    guard !request.isLiveTv, appState.holdSpeedRate > 1.05 else { return }
                                    if active {
                                        isHoldSpeedActive = true
                                        vlc.setPlaybackRate(Float(appState.holdSpeedRate))
                                    } else if isHoldSpeedActive {
                                        isHoldSpeedActive = false
                                        vlc.setPlaybackRate(1.0)
                                    }
                                },
                                onExitPlayer: {
                                    // Anti-double-déclenchement : si le HUD vient tout juste d'être masqué par Retour (< 350 ms), ne pas quitter !
                                    guard Date().timeIntervalSince(lastHudHiddenAt) > 0.35 else { return }
                                    persistProgressNow()
                                    dismiss()
                                }
                            )
                            .allowsHitTesting(false)

                            Color.clear
                                .frame(width: 1, height: 1)
                                .opacity(0.001)
                                .focusable(true)
                                .focused($hiddenRemoteFocus)
                                .accessibilityLabel("Afficher les contrôles du lecteur")
                                .onAppear {
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                        hiddenRemoteFocus = true
                                    }
                                }
                        }
                    }
                }
                #endif
                #if os(iOS)
                .overlay {
                    if !isVoiceOverEnabled {
                        // Zones double-tap gauche/droite (-10s / +10s) style Netflix quand VoiceOver est désactivé
                        GeometryReader { geo in
                            HStack(spacing: 0) {
                                Color.clear
                                    .contentShape(Rectangle())
                                    .frame(width: geo.size.width * 0.35)
                                    .onTapGesture(count: 2) {
                                        triggerDoubleTapSeek(-10)
                                    }
                                    .onTapGesture(count: 1) {
                                        toggleControlsOverlay()
                                    }

                                Color.clear
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        toggleControlsOverlay()
                                    }
                                    .onLongPressGesture(minimumDuration: 0.35, maximumDistance: 50, pressing: { pressing in
                                        guard !request.isLiveTv, appState.holdSpeedRate > 1.05 else { return }
                                        if !pressing && isHoldSpeedActive {
                                            isHoldSpeedActive = false
                                            vlc.setPlaybackRate(1.0)
                                        }
                                    }, perform: {
                                        guard !request.isLiveTv, appState.holdSpeedRate > 1.05 else { return }
                                        isHoldSpeedActive = true
                                        vlc.setPlaybackRate(Float(appState.holdSpeedRate))
                                    })

                                Color.clear
                                    .contentShape(Rectangle())
                                    .frame(width: geo.size.width * 0.35)
                                    .onTapGesture(count: 2) {
                                        triggerDoubleTapSeek(10)
                                    }
                                    .onTapGesture(count: 1) {
                                        toggleControlsOverlay()
                                    }
                            }
                        }
                        .ignoresSafeArea()
                    } else {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {
                                toggleControlsOverlay()
                            }
                    }
                }
                #endif

            // Feedback visuel discret double-tap (-10s / +10s)
            if seekFlashDelta != 0 {
                HStack {
                    if seekFlashDelta < 0 {
                        seekFlashBadge(delta: seekFlashDelta)
                            .padding(.leading, 36)
                        Spacer()
                    } else {
                        Spacer()
                        seekFlashBadge(delta: seekFlashDelta)
                            .padding(.trailing, 36)
                    }
                }
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }

            if vlc.isBuffering {
                ProgressView()
                    .tint(AppBrandTheme.accent)
                    .scaleEffect(1.35)
                    .padding(20)
                    .background(Color.black.opacity(0.65))
                    .clipShape(Circle())
            }

            // Pastille flottante d'accélération maintenue (1,25× à 3×) ou toast discret
            if isHoldSpeedActive {
                let rateFmt = appState.holdSpeedRate.truncatingRemainder(dividingBy: 1) == 0
                    ? "\(Int(appState.holdSpeedRate))×"
                    : String(format: "%.2f×", appState.holdSpeedRate).replacingOccurrences(of: ".", with: ",")
                VStack {
                    Text("⏩ Accélération \(rateFmt)")
                        .font(.subheadline.weight(.black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(AppBrandTheme.accent.opacity(0.92))
                        .clipShape(Capsule())
                        .padding(.top, 26)
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            } else if !langToastText.isEmpty {
                VStack {
                    Text(langToastText)
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.84))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
                        .padding(.top, 28)
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            // Sous-titres haute lisibilité (opacité texte + opacité arrière-plan réglables, valeurs de base par défaut)
            VStack {
                Spacer()
                if !subtitleController.currentText.isEmpty {
                    let bgOp = appState.subtitleBackgroundOpacity
                    let txtOp = max(0.3, min(1.0, appState.subtitleTextOpacity))
                    Text(subtitleController.currentText)
                        .font(.system(size: baseSubtitlePointSize * appState.subtitleFontScale, weight: .bold))
                        .foregroundStyle(.white.opacity(txtOp))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, bgOp > 0.01 ? 20 : 10)
                        .padding(.vertical, bgOp > 0.01 ? 10 : 4)
                        .background(bgOp > 0.01 ? Color.black.opacity(bgOp) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.95), radius: bgOp > 0.01 ? 6 : 3, x: 0, y: 2)
                        .shadow(color: bgOp > 0.01 ? .clear : .black.opacity(0.9), radius: 1, x: 0, y: 0)
                        .padding(.horizontal, 24)
                        .padding(.bottom, showControls ? 130 : subtitleBottomPadding)
                        .accessibilityHidden(true)
                }
            }

            // HUD BOX TV STYLE FREEBOX POP (EXCLUSIF MODE TV — ZÉRO IMPACT SUR LE LECTEUR STREAMING !)
            if request.isLiveTv && showControls && !showTvEpgDrawer && !showSourcesSheet && !showAvSheet {
                tvBoxHudOverlay
            }

            // GUIDE TV EPG INTÉGRÉ AU LECTEUR BOX TV (AVANT / EN COURS / APRÈS + ZAPPING 1 CLIC)
            if request.isLiveTv && showTvEpgDrawer {
                tvEpgDrawerOverlay
            }

            // HUD NETFLIX ÉPURÉ (tap partout en dehors des boutons masque immédiatement les contrôles)
            if !request.isLiveTv && showControls && !showNextEpisodeCard && !showEndSuggestions && !showAvSheet && !showSourcesSheet {
                ZStack {
                    LinearGradient(
                        colors: [Color.black.opacity(0.78), .clear, .clear, Color.black.opacity(0.86)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                    VStack {
                        // Barre haute minimaliste (Retour + Titre centré)
                        HStack(spacing: 12) {
                            #if os(iOS)
                            Button {
                                persistProgressNow()
                                dismiss()
                            } label: {
                                Image(systemName: "chevron.backward")
                                    .font(.title3.bold())
                                    .foregroundStyle(.white)
                                    .frame(width: 44, height: 44)
                                    .background(Color.white.opacity(0.15))
                                    .clipShape(Circle())
                            }
                            .accessibilityLabel("Quitter le lecteur")
                            #endif

                            Spacer()

                            VStack(spacing: 2) {
                                Text(activeTitle)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                let hudSub = [
                                    activeLanguageMode.shortLabel,
                                    activeLanguageMode == .vf
                                        ? "Français • ST coupés"
                                        : (subtitleController.cuesCount > 0 ? "VO + ST FR (\(subtitleController.cuesCount))" : "VO + ST FR"),
                                    vlc.isHeadphoneOutputActive ? "Casque optimisé" : nil
                                ].compactMap { $0 }.joined(separator: " • ")
                                if !hudSub.isEmpty {
                                    Text(hudSub)
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.75))
                                        .lineLimit(1)
                                }
                            }

                            Spacer()

                            #if os(iOS)
                            Color.clear.frame(width: 44, height: 44)
                            #endif
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 10)

                        Spacer()

                        // Contrôles centraux épurés : -10s / +10s affichés UNIQUEMENT si VoiceOver est activé !
                        HStack(spacing: centerSpacing) {
                            if isVoiceOverEnabled {
                                Button {
                                    vlc.seek(by: -10)
                                    scheduleAutoHideControls()
                                } label: {
                                    Image(systemName: "gobackward.10")
                                        .font(.system(size: centerIconSize, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 60, height: 60)
                                        .background(Color.black.opacity(0.45))
                                        .clipShape(Circle())
                                }
                                .accessibilityLabel("Reculer de 10 secondes")
                            }

                            Button {
                                let nowPlaying = vlc.togglePlayPause()
                                if !nowPlaying { subtitleController.stopSpeaking() }
                                scheduleAutoHideControls()
                            } label: {
                                Image(systemName: vlc.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: playIconSize, weight: .bold))
                                    .foregroundStyle(.black)
                                    .frame(width: playButtonSize, height: playButtonSize)
                                    .background(Color.white.opacity(0.95))
                                    .clipShape(Circle())
                            }
                            #if os(tvOS)
                            .focused($playButtonFocused)
                            #endif
                            .accessibilityLabel(vlc.isPlaying ? "Mettre en pause" : "Lire")

                            if isVoiceOverEnabled {
                                Button {
                                    vlc.seek(by: 10)
                                    scheduleAutoHideControls()
                                } label: {
                                    Image(systemName: "goforward.10")
                                        .font(.system(size: centerIconSize, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 60, height: 60)
                                        .background(Color.black.opacity(0.45))
                                        .clipShape(Circle())
                                }
                                .accessibilityLabel("Avancer de 10 secondes")
                            }
                        }

                        Spacer()

                        // Barre basse Netflix (aperçu vidéo précis à la seconde près + timeline + actions propres)
                        VStack(spacing: 12) {
                            if appState.seekPreviewEnabled, let previewSec = seekPreviewSeconds, vlc.durationSeconds > 1 {
                                PlayerScrubPreviewOverlay(
                                    previewSec: previewSec,
                                    duration: vlc.durationSeconds,
                                    thumbUrl: currentPreviewThumbUrl,
                                    streamUrl: currentPreviewStreamUrl,
                                    isTrailer: request.isTrailer,
                                    extractor: scrubPreviewExtractor,
                                    timeLabel: formatTime(previewSec),
                                    isTV: isPlayerTV
                                )
                            }
                            #if os(iOS)
                            if vlc.durationSeconds > 1 {
                                HStack(spacing: 10) {
                                    Text(formatTime(vlc.currentTimeSeconds))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.white)
                                    Slider(
                                        value: Binding(
                                            get: { vlc.currentTimeSeconds },
                                            set: {
                                                vlc.seek(toSeconds: $0)
                                                if appState.seekPreviewEnabled { seekPreviewSeconds = $0 }
                                            }
                                        ),
                                        in: 0...max(vlc.durationSeconds, 1),
                                        onEditingChanged: { editing in
                                            isDraggingSlider = editing
                                            if !editing {
                                                seekPreviewSeconds = nil
                                                scheduleAutoHideControls()
                                            }
                                        }
                                    )
                                    .tint(AppBrandTheme.accent)
                                    Text(formatTime(vlc.durationSeconds))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.white)
                                }
                                .padding(.horizontal, 18)
                            }
                            #else
                            if vlc.durationSeconds > 1 {
                                HStack(spacing: 12) {
                                    Text(formatTime(vlc.currentTimeSeconds))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.white)
                                    ProgressView(value: min(vlc.currentTimeSeconds, vlc.durationSeconds), total: max(vlc.durationSeconds, 1))
                                        .tint(AppBrandTheme.accent)
                                    Text(formatTime(vlc.durationSeconds))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.white)
                                }
                                .padding(.horizontal, 44)
                            }
                            #endif

                            HStack(spacing: 28) {
                                // Unique bouton VF / VOSTFR (1 clic pour basculer instantanément, coupe automatiquement les ST en VF)
                                Button {
                                    let nextMode: PlaybackLanguageMode = (activeLanguageMode == .vf) ? .vostfr : .vf
                                    applyPlayerLanguageMode(nextMode, showToast: true, allowStreamFallback: true)
                                    scheduleAutoHideControls()
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: activeLanguageMode == .vf ? "speaker.wave.2.fill" : "captions.bubble.fill")
                                            .font(.title3)
                                        Text(activeLanguageMode == .vf ? (request.originalLanguage?.lowercased() == "ar" ? "VF → VO Arabe" : "VF → VOSTFR") : (request.originalLanguage?.lowercased() == "ar" ? "VO Arabe → VF" : "VOSTFR → VF"))
                                            .font(.caption2.weight(.bold))
                                    }
                                }
                                .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: true, horizontalPadding: 18, verticalPadding: 10))
                                .accessibilityLabel("Mode actuel \(activeLanguageMode.shortLabel). Appuyez pour passer en \(activeLanguageMode == .vf ? "VOSTFR" : "VF")")

                                // Bouton 1 clic « AD : ON / OFF » (Audiodescription FR automatique)
                                Button {
                                    Task { await toggleAudioDescriptionMode() }
                                    scheduleAutoHideControls()
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: activeAudioDescMode ? "ear.badge.checkmark" : "ear")
                                            .font(.title3)
                                        Text(isSearchingAudioDesc ? "AD : …" : (activeAudioDescMode ? "AD : ON" : "AD : OFF"))
                                            .font(.caption2.weight(.bold))
                                    }
                                }
                                .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: activeAudioDescMode, accentColor: .blue, horizontalPadding: 16, verticalPadding: 10))
                                .accessibilityLabel(activeAudioDescMode ? "Audiodescription française activée. Appuyez pour désactiver." : "Audiodescription française désactivée. Appuyez pour rechercher et activer l'audiodescription.")

                                // Bouton 1 clic « Voix ST : ON / OFF » mémorisé par profil (d'office ON pour Yanis, coupable en 1 clic pour un proche !)
                                if activeLanguageMode == .vostfr {
                                    Button {
                                        let nextVoice = !subtitleController.isReadingEnabled
                                        subtitleController.isReadingEnabled = nextVoice
                                        if !nextVoice { subtitleController.stopSpeaking() }
                                        appState.autoReadSubtitles = nextVoice
                                        appState.saveAccessibilitySettings()
                                        presentLangToast(nextVoice ? "Lecture vocale activée (mémorisée sur ce profil)" : "Lecture vocale coupée (ST écrits conservés)")
                                        scheduleAutoHideControls()
                                    } label: {
                                        VStack(spacing: 4) {
                                            Image(systemName: subtitleController.isReadingEnabled ? "waveform.circle.fill" : "speaker.slash.fill")
                                                .font(.title3)
                                            Text(subtitleController.isReadingEnabled ? "Voix ST : ON" : "Voix ST : OFF")
                                                .font(.caption2.weight(.bold))
                                        }
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: subtitleController.isReadingEnabled, accentColor: .purple, horizontalPadding: 16, verticalPadding: 10))
                                    .accessibilityLabel(subtitleController.isReadingEnabled ? "Lecture vocale des sous-titres activée. Appuyez pour couper." : "Lecture vocale des sous-titres coupée. Appuyez pour activer.")
                                }

                                // Bouton style Netflix : Audio & Sous-titres (choix manuel de toutes les pistes + fallback)
                                Button {
                                    avSheetFallbackNotice = nil
                                    showAvSheet = true
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: "text.bubble")
                                            .font(.title3)
                                        Text("Audio & ST")
                                            .font(.caption2.weight(.semibold))
                                    }
                                }
                                .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 16, verticalPadding: 10))
                                .accessibilityLabel("Audio et sous-titres manuels style Netflix")

                                if let nextEp = nextEpisode {
                                    Button {
                                        Task { await loadNextEpisode(nextEp) }
                                    } label: {
                                        VStack(spacing: 4) {
                                            Image(systemName: "forward.end")
                                                .font(.title3)
                                            Text("Suivant")
                                                .font(.caption2.weight(.semibold))
                                        }
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 16, verticalPadding: 10))
                                }

                                if activeStreams.count > 1 {
                                    Button {
                                        showSourcesSheet = true
                                    } label: {
                                        VStack(spacing: 4) {
                                            Image(systemName: "slider.horizontal.3")
                                                .font(.title3)
                                            Text("Sources")
                                                .font(.caption2.weight(.semibold))
                                        }
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 16, verticalPadding: 10))
                                }

                                if !request.isLiveTv && !request.isTrailer {
                                    Button {
                                        if !WatchPartyManager.shared.isActive {
                                            let nm = appState.activeProfile?.name ?? "Ami"
                                            WatchPartyManager.shared.createRoom(
                                                media: WatchPartyMedia(
                                                    id: request.canonicalContentId ?? request.preview.id,
                                                    type: request.preview.type,
                                                    name: request.preview.name,
                                                    poster: request.preview.poster,
                                                    episodeId: activeEpisodeId
                                                ),
                                                myName: nm
                                            )
                                        }
                                        showWatchPartySheet = true
                                    } label: {
                                        VStack(spacing: 4) {
                                            Image(systemName: "person.2.fill")
                                                .font(.title3)
                                            Text(WatchPartyManager.shared.isActive ? "Party (\(max(1, WatchPartyManager.shared.members.count)))" : "Party")
                                                .font(.caption2.weight(.semibold))
                                        }
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: WatchPartyManager.shared.isActive, horizontalPadding: 16, verticalPadding: 10))
                                }

                                #if os(tvOS)
                                Button {
                                    withAnimation { showControls = false }
                                } label: {
                                    Label("Masquer", systemImage: "eye.slash")
                                        .font(.caption.bold())
                                }
                                .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 16, verticalPadding: 10))
                                #endif
                            }
                            .padding(.horizontal, 12)
                        }
                        .padding(.bottom, 18)
                    }
                }
                .transition(.opacity)
            }

            if !request.isLiveTv && !request.isTrailer {
                PlayerWatchPartySyncOverlay(
                    vlc: vlc,
                    media: WatchPartyMedia(
                        id: request.canonicalContentId ?? request.preview.id,
                        type: request.preview.type,
                        name: request.preview.name,
                        poster: request.preview.poster,
                        episodeId: activeEpisodeId
                    ),
                    showSheet: $showWatchPartySheet,
                    onToast: { presentLangToast($0) }
                )
            }

            // BOUTON CLIQUABLE « PASSER L'INTRO / LE RÉCAP / L'OUTRO » (style Netflix, ZÉRO saut automatique !)
            if let skipSeg = activeSkipSegment, !showNextEpisodeCard, !showEndSuggestions {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            skipSegmentManually(skipSeg)
                        } label: {
                            HStack(spacing: 8) {
                                Text(skipSeg.kind.buttonTitle)
                                    .font(isPlayerTV ? .headline.bold() : .subheadline.bold())
                                Image(systemName: skipSeg.kind.systemImage)
                                    .font(isPlayerTV ? .subheadline.bold() : .caption.bold())
                            }
                            #if !os(tvOS)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            .background(Color.white.opacity(0.95))
                            .foregroundStyle(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .shadow(color: .black.opacity(0.55), radius: 10)
                            #endif
                        }
                        #if os(tvOS)
                        .buttonStyle(PirateFlixFocusPillButtonStyle(
                            isSelected: true,
                            accentColor: AppBrandTheme.accent,
                            cornerRadius: 12,
                            horizontalPadding: 28,
                            verticalPadding: 14
                        ))
                        .focused($skipButtonFocused)
                        #else
                        .buttonStyle(.plain)
                        #endif
                        .accessibilityLabel("\(skipSeg.kind.buttonTitle), bouton cliquable")
                    }
                    .padding(.trailing, isPlayerTV ? 54 : 22)
                    .padding(.bottom, showControls ? (isPlayerTV ? 175 : 138) : (isPlayerTV ? 76 : 42))
                }
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            }

            // ÉCRAN / CARTE « ÉPISODE SUIVANT » (100 % FR + arrière-plan raccord avec la série + retour Accueil direct)
            if showNextEpisodeCard, let nextEp = nextEpisode {
                let epToShow: VideoEpisode = (translatedNextEp?.id == nextEp.id ? translatedNextEp : nil) ?? nextEp
                let endBackdropURL = request.preview.background ?? epToShow.thumbnail ?? request.preview.poster
                Group {
                if isEpisodeEndedScreen {
                    // Écran centré cinématique avec arrière-plan HD raccord avec la série
                    ZStack {
                        CachedAsyncImage(urlString: endBackdropURL, contentMode: .fill) {
                            Color.black
                        }
                        .ignoresSafeArea()

                        LinearGradient(
                            colors: [
                                Color.black.opacity(0.62),
                                Color(red: 0.04, green: 0.04, blue: 0.07).opacity(0.84),
                                Color.black.opacity(0.95)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea()

                        VStack(spacing: isPlayerTV ? 22 : 16) {
                            Text("ÉPISODE TERMINÉ")
                                .font(.caption.weight(.black))
                                .tracking(1.6)
                                .foregroundStyle(AppBrandTheme.accent)

                            OfficialTitleLogoView(
                                item: request.preview,
                                maxHeight: isPlayerTV ? 86 : 56,
                                maxWidth: isPlayerTV ? 480 : 280,
                                fallbackFont: isPlayerTV ? .title.bold() : .title2.bold(),
                                alignment: .center
                            )

                            HStack(alignment: .center, spacing: isPlayerTV ? 22 : 14) {
                                if let thumbURL = epToShow.thumbnail ?? request.preview.background ?? request.preview.poster {
                                    CachedAsyncImage(urlString: thumbURL, contentMode: .fill) {
                                        Color.white.opacity(0.08)
                                    }
                                    .frame(width: isPlayerTV ? 240 : 126, height: isPlayerTV ? 135 : 72)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .stroke(Color.white.opacity(0.20), lineWidth: 1)
                                    )
                                }
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Épisode suivant prêt :")
                                        .font(isPlayerTV ? .callout : .caption)
                                        .foregroundStyle(.white.opacity(0.75))
                                    Text(epToShow.displayTitle)
                                        .font(isPlayerTV ? .title3.bold() : .headline.bold())
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                    if let ov = epToShow.overview?.trimmingCharacters(in: .whitespacesAndNewlines), !ov.isEmpty {
                                        Text(ov)
                                            .font(isPlayerTV ? .footnote : .caption2)
                                            .foregroundStyle(.white.opacity(0.76))
                                            .lineLimit(2)
                                    }
                                    Text("Enchaînement manuel (modifiable dans Réglages)")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.62))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            HStack(spacing: isPlayerTV ? 20 : 12) {
                                Button {
                                    cancelNextEpisodeCountdown()
                                    showNextEpisodeCard = false
                                    isEpisodeEndedScreen = false
                                    Task { await loadNextEpisode(epToShow) }
                                } label: {
                                    Label("Lancer l'épisode suivant", systemImage: "play.fill")
                                    .font(isPlayerTV ? .headline.bold() : .subheadline.bold())
                                    #if !os(tvOS)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 13)
                                    .background(.white)
                                    .foregroundStyle(.black)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    #endif
                                }
                                #if os(tvOS)
                                .buttonStyle(PirateFlixFocusPillButtonStyle(
                                    isSelected: true,
                                    accentColor: AppBrandTheme.accent,
                                    cornerRadius: 14,
                                    horizontalPadding: 30,
                                    verticalPadding: 16
                                ))
                                .focused($nextEpButtonFocused)
                                #else
                                .buttonStyle(.plain)
                                #endif

                                Button {
                                    returnToHomeFromPlayer()
                                } label: {
                                    Label("Revenir à l'accueil", systemImage: "house.fill")
                                        .font(isPlayerTV ? .headline.bold() : .subheadline.bold())
                                        #if !os(tvOS)
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 13)
                                        .background(Color.white.opacity(0.18))
                                        .foregroundStyle(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                        #endif
                                }
                                #if os(tvOS)
                                .buttonStyle(PirateFlixFocusPillButtonStyle(
                                    isSelected: false,
                                    cornerRadius: 14,
                                    horizontalPadding: 28,
                                    verticalPadding: 16
                                ))
                                #else
                                .buttonStyle(.plain)
                                #endif
                            }

                            // Votes rapides J'aime / Je n'aime pas
                            HStack(spacing: 16) {
                                Button {
                                    appState.setRating(.liked, for: request.preview)
                                } label: {
                                    Label("J'aime", systemImage: appState.isLiked(request.preview) ? "hand.thumbsup.fill" : "hand.thumbsup")
                                        .font(isPlayerTV ? .callout.bold() : .caption.bold())
                                        #if !os(tvOS)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                        .background(appState.isLiked(request.preview) ? Color.green.opacity(0.85) : Color.white.opacity(0.12))
                                        .foregroundStyle(.white)
                                        .clipShape(Capsule())
                                        #endif
                                }
                                #if os(tvOS)
                                .buttonStyle(PirateFlixFocusPillButtonStyle(
                                    isSelected: appState.isLiked(request.preview),
                                    accentColor: Color.green.opacity(0.85),
                                    cornerRadius: 999,
                                    horizontalPadding: 22,
                                    verticalPadding: 12
                                ))
                                #else
                                .buttonStyle(.plain)
                                #endif

                                Button {
                                    appState.setRating(.disliked, for: request.preview)
                                } label: {
                                    Label("Je n'aime pas", systemImage: appState.isDisliked(request.preview) ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                                        .font(isPlayerTV ? .callout.bold() : .caption.bold())
                                        #if !os(tvOS)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                        .background(appState.isDisliked(request.preview) ? Color.red.opacity(0.85) : Color.white.opacity(0.12))
                                        .foregroundStyle(.white)
                                        .clipShape(Capsule())
                                        #endif
                                }
                                #if os(tvOS)
                                .buttonStyle(PirateFlixFocusPillButtonStyle(
                                    isSelected: appState.isDisliked(request.preview),
                                    accentColor: Color.red.opacity(0.85),
                                    cornerRadius: 999,
                                    horizontalPadding: 22,
                                    verticalPadding: 12
                                ))
                                #else
                                .buttonStyle(.plain)
                                #endif
                            }
                        }
                        .padding(isPlayerTV ? 42 : 22)
                        .frame(maxWidth: isPlayerTV ? 880 : 480)
                        .background(Color(red: 0.06, green: 0.06, blue: 0.09).opacity(0.84))
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22)
                                .stroke(Color.white.opacity(0.18), lineWidth: 1)
                        )
                    }
                    .transition(.opacity)
                } else {
                    // Carte flottante pendant le générique (titre 100 % FR + choix complet sans troncature)
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            VStack(alignment: .leading, spacing: isPlayerTV ? 14 : 10) {
                                HStack(spacing: 8) {
                                    Text("ÉPISODE SUIVANT")
                                        .font(.caption.weight(.black))
                                        .tracking(1.2)
                                        .foregroundStyle(AppBrandTheme.accent)
                                    Spacer()
                                    if shouldAutoAdvanceNext {
                                        Text("Lancement auto à la fin")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.white.opacity(0.75))
                                    } else {
                                        Text("Enchaînement manuel")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.white.opacity(0.65))
                                    }
                                }

                                Text(epToShow.displayTitle)
                                    .font(isPlayerTV ? .title3.bold() : .subheadline.bold())
                                    .foregroundStyle(.white)
                                    .lineLimit(2)

                                HStack(spacing: isPlayerTV ? 14 : 8) {
                                    Button {
                                        cancelNextEpisodeCountdown()
                                        showNextEpisodeCard = false
                                        isEpisodeEndedScreen = false
                                        Task { await loadNextEpisode(epToShow) }
                                    } label: {
                                        Label("Lancer l'épisode suivant", systemImage: "play.fill")
                                        .font(isPlayerTV ? .callout.bold() : .caption.bold())
                                        #if !os(tvOS)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .background(.white)
                                        .foregroundStyle(.black)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        #endif
                                    }
                                    #if os(tvOS)
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(
                                        isSelected: true,
                                        accentColor: AppBrandTheme.accent,
                                        cornerRadius: 12,
                                        horizontalPadding: 22,
                                        verticalPadding: 14
                                    ))
                                    .focused($nextEpButtonFocused)
                                    #else
                                    .buttonStyle(.plain)
                                    #endif

                                    Button {
                                        returnToHomeFromPlayer()
                                    } label: {
                                        Label("Accueil", systemImage: "house.fill")
                                            .font(isPlayerTV ? .callout.bold() : .caption.bold())
                                            #if !os(tvOS)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 10)
                                            .background(Color.white.opacity(0.18))
                                            .foregroundStyle(.white)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                            #endif
                                    }
                                    #if os(tvOS)
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(
                                        isSelected: false,
                                        cornerRadius: 12,
                                        horizontalPadding: 20,
                                        verticalPadding: 14
                                    ))
                                    #else
                                    .buttonStyle(.plain)
                                    #endif

                                    Button {
                                        watchCreditsNow()
                                    } label: {
                                        Text("Générique")
                                            .font(isPlayerTV ? .callout.bold() : .caption.bold())
                                            #if !os(tvOS)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 10)
                                            .background(Color.white.opacity(0.12))
                                            .foregroundStyle(.white)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                            #endif
                                    }
                                    #if os(tvOS)
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(
                                        isSelected: false,
                                        cornerRadius: 12,
                                        horizontalPadding: 20,
                                        verticalPadding: 14
                                    ))
                                    #else
                                    .buttonStyle(.plain)
                                    #endif
                                    .accessibilityLabel("Regarder le générique")
                                }
                            }
                            .padding(isPlayerTV ? 24 : 16)
                            .frame(maxWidth: isPlayerTV ? 760 : 390, alignment: .leading)
                            .background(Color(red: 0.08, green: 0.08, blue: 0.11).opacity(0.95))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.7), radius: 18)
                        }
                        .padding(.trailing, isPlayerTV ? 48 : 14)
                        .padding(.bottom, isPlayerTV ? 56 : 30)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                }
                .task(id: nextEp.id) {
                    var updated = nextEp
                    let rawTitle = (nextEp.title ?? nextEp.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let rawOv = (nextEp.overview ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    var frTitle = nextEp.title
                    var frOv = nextEp.overview
                    if !rawTitle.isEmpty && StremioClient.needsFrenchTranslation(rawTitle) {
                        frTitle = await StremioClient.shared.translateToFrench(rawTitle)
                    }
                    if !rawOv.isEmpty && StremioClient.needsFrenchTranslation(rawOv) {
                        frOv = await StremioClient.shared.translateToFrench(rawOv)
                    }
                    updated = VideoEpisode(
                        id: nextEp.id,
                        title: frTitle,
                        name: frTitle ?? nextEp.name,
                        season: nextEp.season,
                        episode: nextEp.episode,
                        released: nextEp.released,
                        overview: frOv,
                        thumbnail: nextEp.thumbnail
                    )
                    translatedNextEp = updated
                }
            }

            // ÉCRAN NETFLIX DE FIN DE FILM / FIN DE SÉRIE : ARRIÈRE-PLAN RACCORD + « À REGARDER ENSUITE » + J'AIME / J'AIME PAS
            if showEndSuggestions {
                ZStack {
                    CachedAsyncImage(urlString: request.preview.background ?? request.preview.poster, contentMode: .fill) {
                        Color.black
                    }
                    .ignoresSafeArea()
                    LinearGradient(
                        colors: [
                            Color.black.opacity(0.68),
                            Color(red: 0.04, green: 0.04, blue: 0.07).opacity(0.86),
                            Color.black.opacity(0.96)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea()
                    VStack(alignment: .leading, spacing: isPlayerTV ? 24 : 16) {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("À regarder ensuite")
                                    .font(isPlayerTV ? .title2.bold() : .title3.bold())
                                    .foregroundStyle(.white)
                                Text("Sélectionné selon vos goûts après « \(request.preview.name) »")
                                    .font(isPlayerTV ? .callout : .caption)
                                    .foregroundStyle(.white.opacity(0.75))
                                    .lineLimit(1)
                            }
                            Spacer()

                            // Votes J'aime / Je n'aime pas pour affiner l'algorithme dès la fin du visionnage
                            HStack(spacing: 12) {
                                Button {
                                    appState.setRating(.liked, for: request.preview)
                                } label: {
                                    Image(systemName: appState.isLiked(request.preview) ? "hand.thumbsup.fill" : "hand.thumbsup")
                                        .font(isPlayerTV ? .headline : .subheadline)
                                        #if !os(tvOS)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(appState.isLiked(request.preview) ? Color.green.opacity(0.85) : Color.white.opacity(0.16))
                                        .foregroundStyle(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        #endif
                                }
                                #if os(tvOS)
                                .buttonStyle(PirateFlixFocusPillButtonStyle(
                                    isSelected: appState.isLiked(request.preview),
                                    accentColor: Color.green.opacity(0.85),
                                    cornerRadius: 12,
                                    horizontalPadding: 18,
                                    verticalPadding: 12
                                ))
                                #else
                                .buttonStyle(.plain)
                                #endif
                                .accessibilityLabel("J'aime ce contenu")

                                Button {
                                    appState.setRating(.disliked, for: request.preview)
                                } label: {
                                    Image(systemName: appState.isDisliked(request.preview) ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                                        .font(isPlayerTV ? .headline : .subheadline)
                                        #if !os(tvOS)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(appState.isDisliked(request.preview) ? Color.red.opacity(0.85) : Color.white.opacity(0.16))
                                        .foregroundStyle(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        #endif
                                }
                                #if os(tvOS)
                                .buttonStyle(PirateFlixFocusPillButtonStyle(
                                    isSelected: appState.isDisliked(request.preview),
                                    accentColor: Color.red.opacity(0.85),
                                    cornerRadius: 12,
                                    horizontalPadding: 18,
                                    verticalPadding: 12
                                ))
                                #else
                                .buttonStyle(.plain)
                                #endif
                                .accessibilityLabel("Je n'aime pas ce contenu")
                            }

                            Button {
                                watchCreditsNow()
                            } label: {
                                Text("Regarder le générique")
                                    .font(isPlayerTV ? .callout.bold() : .caption.bold())
                                    #if !os(tvOS)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(Color.white.opacity(0.18))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    #endif
                            }
                            #if os(tvOS)
                            .buttonStyle(PirateFlixFocusPillButtonStyle(
                                isSelected: false,
                                cornerRadius: 12,
                                horizontalPadding: 22,
                                verticalPadding: 12
                            ))
                            #else
                            .buttonStyle(.plain)
                            #endif

                            Button {
                                returnToHomeFromPlayer()
                            } label: {
                                Label("Accueil", systemImage: "house.fill")
                                    .font(isPlayerTV ? .callout.bold() : .caption.bold())
                                    #if !os(tvOS)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(AppBrandTheme.accent)
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    #endif
                            }
                            #if os(tvOS)
                            .buttonStyle(PirateFlixFocusPillButtonStyle(
                                isSelected: true,
                                accentColor: AppBrandTheme.accent,
                                cornerRadius: 12,
                                horizontalPadding: 22,
                                verticalPadding: 12
                            ))
                            #else
                            .buttonStyle(.plain)
                            #endif
                        }

                        if endSuggestions.isEmpty {
                            Text("Chargement des suggestions personnalisées...")
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 24)
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: isPlayerTV ? 28 : 14) {
                                    ForEach(endSuggestions.prefix(8), id: \.uniqueKey) { sug in
                                        Button {
                                            openSuggestedTitle(sug)
                                        } label: {
                                            PosterCardView(item: sug)
                                        }
                                        #if os(tvOS)
                                        .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 12))
                                        #else
                                        .buttonStyle(.plain)
                                        #endif
                                    }
                                }
                                .padding(.vertical, 8)
                            }
                        }
                    }
                    .padding(isPlayerTV ? 48 : 20)
                }
                .transition(.opacity)
            }
            // PANNEAU INTÉGRÉ « AUDIO & SOUS-TITRES » (remplace .sheet tvOS : zéro écran noir, zéro fiche série en fond !)
            if showAvSheet {
                avSettingsOverlay
                    .zIndex(40)
                    .transition(.opacity)
            }

            // PANNEAU INTÉGRÉ « SOURCES » (remplace .sheet tvOS : la surface vidéo reste attachée en permanence !)
            if showSourcesSheet {
                sourcesOverlay
                    .zIndex(45)
                    .transition(.opacity)
            }
        }
        .onChange(of: appState.isVoiceOverActive) { _, running in
            // Si VoiceOver est activé PENDANT la lecture vidéo : affiche les contrôles et rafraîchit l'arbre AX !
            if running {
                showControls = true
                scheduleAutoHideControls()
                #if canImport(UIKit)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    UIAccessibility.post(notification: .screenChanged, argument: nil)
                }
                #endif
            }
        }
        #if os(tvOS)
        .onChange(of: showControls) { _, visible in
            guard !showAvSheet && !showSourcesSheet else { return }
            if !visible {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    hiddenRemoteFocus = true
                }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    playButtonFocused = true
                }
            }
        }
        .onChange(of: showAvSheet) { _, open in
            if open {
                hideControlsTask?.cancel()
            } else {
                showControls = true
                scheduleAutoHideControls()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    playButtonFocused = true
                }
            }
        }
        .onChange(of: showTvEpgDrawer) { _, open in
            if open {
                hideControlsTask?.cancel()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    tvDrawerRemoteFocused = true
                }
            } else if !showSourcesSheet && !showAvSheet {
                if showControls {
                    scheduleAutoHideControls()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                        playButtonFocused = true
                    }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                        hiddenRemoteFocus = true
                    }
                }
            }
        }
        .onChange(of: showSourcesSheet) { _, open in
            if open {
                hideControlsTask?.cancel()
            } else {
                showControls = true
                scheduleAutoHideControls()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    playButtonFocused = true
                }
            }
        }
        .onPlayPauseCommand {
            if showAvSheet || showSourcesSheet {
                withAnimation(.easeOut(duration: 0.16)) {
                    showAvSheet = false
                    showSourcesSheet = false
                }
            }
            let nowPlaying = vlc.togglePlayPause()
            if !nowPlaying { subtitleController.stopSpeaking() }
            withAnimation(.easeInOut(duration: 0.16)) { showControls = true }
            scheduleAutoHideControls()
        }
        .onMoveCommand { direction in
            if showAvSheet || showSourcesSheet { return }
            if request.isLiveTv && showTvEpgDrawer {
                handleTvDrawerMove(direction)
                return
            }
            if !showControls {
                if request.isLiveTv {
                    switch direction {
                    case .up, .down:
                        openTvDrawer()
                    case .left:
                        seekLiveTvTimeshift(seconds: -10)
                    case .right:
                        seekLiveTvTimeshift(seconds: 10)
                    @unknown default:
                        break
                    }
                    return
                }
                switch direction {
                case .left:
                    triggerDoubleTapSeek(-10)
                case .right:
                    triggerDoubleTapSeek(10)
                case .up, .down:
                    withAnimation { showControls = true }
                    scheduleAutoHideControls()
                @unknown default:
                    break
                }
            } else {
                scheduleAutoHideControls()
            }
        }
        .onExitCommand {
            if showTvEpgDrawer {
                if tvDrawerProgramStripOpen {
                    withAnimation(.easeOut(duration: 0.16)) {
                        tvDrawerProgramStripOpen = false
                        tvDrawerProgramIdx = 0
                    }
                } else {
                    withAnimation(.easeOut(duration: 0.16)) {
                        showTvEpgDrawer = false
                        tvDrawerProgramStripOpen = false
                    }
                }
            } else if showTvProgramInfo {
                withAnimation(.easeOut(duration: 0.16)) { showTvProgramInfo = false }
            } else if showSourcesSheet {
                withAnimation(.easeOut(duration: 0.16)) { showSourcesSheet = false }
            } else if showAvSheet {
                avSheetFallbackNotice = nil
                withAnimation(.easeOut(duration: 0.16)) { showAvSheet = false }
            } else if showNextEpisodeCard || showEndSuggestions {
                if isEpisodeEndedScreen {
                    persistProgressNow()
                    dismiss()
                } else {
                    watchCreditsNow()
                }
            } else if showControls {
                // 1er appui sur Retour lorsque l'interface du lecteur est visible -> masque le HUD (sans quitter !)
                lastHudHiddenAt = Date()
                hideControlsTask?.cancel()
                withAnimation(.easeOut(duration: 0.2)) { showControls = false }
            } else {
                // 2e appui sur Retour lorsque l'interface est déjà masquée -> quitte proprement l'épisode
                guard Date().timeIntervalSince(lastHudHiddenAt) > 0.35 else { return }
                persistProgressNow()
                dismiss()
            }
        }
        #endif
        .onAppear {
            #if os(iOS)
            OrientationLockManager.shared.lockLandscape()
            #endif
            appState.isVideoPlayerActive = true
            appState.showScreensaverNow = false
            activeStreams = request.streams
            activeSubtitles = request.subtitles
            activeSelectedSub = request.selectedSubtitle
            activeEpisodeId = request.episodeId
            activeEpisodeTitle = request.episodeTitle
            activeTitle = request.title
            currentLiveTvChannel = request.tvChannel
            if request.isLiveTv {
                startTvClockLoop()
                if appState.tvEpgMap.isEmpty { appState.refreshTvEpg(forceFull: true) }
            }
            activeAudioDescMode = request.isTrailer ? false : appState.preferredAudioDesc(for: request.preview, canonicalId: request.canonicalContentId)
            if request.isTrailer {
                let firstSt = request.streams.indices.contains(request.startIndex) ? request.streams[request.startIndex] : request.streams.first
                let firstBlob = "\(firstSt?.name ?? "") \(firstSt?.title ?? "")".uppercased()
                activeLanguageMode = firstBlob.contains("VF") ? .vf : .vostfr
            } else {
                activeLanguageMode = (activeAudioDescMode || isFrenchOriginalContent)
                    ? .vf
                    : appState.preferredLanguageMode(for: request.preview, canonicalId: request.canonicalContentId)
            }
            triedAutoStreamSwitchModes = []

            subtitleController.configure(
                enabled: appState.autoReadSubtitles && (activeLanguageMode == .vostfr) && !activeAudioDescMode && !isFrenchOriginalContent,
                mode: appState.subtitleReadMode,
                rate: appState.subtitleSpeechRate,
                neuralVoice: appState.neuralTtsVoice,
                neuralVolume: appState.neuralTtsVolume,
                neuralRate: appState.neuralTtsRate
            )
            // Pré-scan silencieux Audiodescription 100 % DIRECT sur l'appareil (0 serveur cloud, illimité)
            if activeStreams.count >= 2 && !activeAudioDescMode {
                let prewarmUrls = activeStreams.compactMap { st -> (String, Int)? in
                    guard let u = st.playableURL?.absoluteString, u.hasPrefix("http") else { return nil }
                    let sc = scoreAdCandidate(st)
                    return sc >= 40 ? (u, sc) : nil
                }.sorted { $0.1 > $1.1 }.prefix(10).map(\.0)
                if !prewarmUrls.isEmpty {
                    Task.detached(priority: .background) {
                        await AudioDescHeaderScanner.shared.prewarmFrenchAudioDesc(urls: prewarmUrls)
                    }
                }
            }
            subtitleController.prepareAudioSession()
            vlc.onInitialLanguageApplied = { applied, matched in
                if activeAudioDescMode {
                    if let adTrack = vlc.selectFrenchAudioDescriptionIfAvailable() {
                        pendingAdAudioIndex = nil
                        applySubtitleStateForMode(.vf)
                        presentLangToast("Audiodescription FR — \(adTrack.name)")
                        return
                    } else if let idx = pendingAdAudioIndex, idx >= 0, idx < vlc.audioTracks.count {
                        let tr = vlc.audioTracks[idx]
                        pendingAdAudioIndex = nil
                        vlc.disableEmbeddedSubtitles()
                        vlc.selectAudioTrack(tr.id)
                        applySubtitleStateForMode(.vf)
                        presentLangToast("Audiodescription FR — \(tr.name)")
                        return
                    } else if !isSearchingAudioDesc {
                        Task { await activateAudioDescriptionFromCloud() }
                    }
                }
                applySubtitleStateForMode(applied)
                if !matched && !triedAutoStreamSwitchModes.contains(activeLanguageMode) {
                    if let altIdx = findAlternativeStreamForMode(activeLanguageMode) {
                        triedAutoStreamSwitchModes.insert(activeLanguageMode)
                        presentLangToast(
                            activeLanguageMode == .vostfr
                                ? "Piste VO absente → bascule auto sur flux MULTI/VOSTFR..."
                                : "Piste VF absente → bascule auto sur flux MULTI/VF..."
                        )
                        playSource(at: altIdx, resetAttempts: false, startAt: vlc.currentTimeSeconds)
                    }
                }
            }
            vlc.onTimeUpdate = { [weak subtitleController] secs, dur, playing in
                subtitleController?.updateExternalTime(seconds: secs, isPlaying: playing)
                if playing && !request.isLiveTv && !request.isTrailer && Date().timeIntervalSince(lastProgressSavedAt) >= 10 {
                    lastProgressSavedAt = Date()
                    appState.saveProgress(
                        item: request.preview,
                        episodeId: activeEpisodeId,
                        episodeTitle: activeEpisodeTitle,
                        position: secs,
                        duration: dur,
                        canonicalContentId: request.canonicalContentId
                    )
                }
                evaluateEndOfPlaybackOverlays(seconds: secs, duration: dur)
            }
            playSource(at: request.startIndex, resetAttempts: true, startAt: request.startAtSeconds)
            loadSkipSegmentsForCurrentMedia()
            scheduleAutoHideControls()
        }
        .task {
            if activeLanguageMode == .vostfr && !isFrenchOriginalContent {
                var subToLoad = request.selectedSubtitle?.isFrench == true ? request.selectedSubtitle : activeSubtitles.first(where: \.isFrench)
                if subToLoad == nil, let base = appState.activeBaseURL {
                    let targetSubId = activeEpisodeId ?? request.canonicalContentId ?? request.preview.id
                    let streamType = (request.preview.type == "movie") ? "movie" : "series"
                    let fetchedSubs = (try? await StremioClient.shared.fetchSubtitles(base: base, type: streamType, id: targetSubId)) ?? []
                    if !fetchedSubs.isEmpty {
                        activeSubtitles = fetchedSubs
                        subToLoad = fetchedSubs.first(where: \.isFrench) ?? fetchedSubs.first
                        activeSelectedSub = subToLoad
                    }
                }
                if let sub = subToLoad, sub.isFrench, subtitleController.selectedNativeMKVTrackNumber == nil {
                    await subtitleController.load(from: sub.url)
                    if subtitleController.cuesCount == 0,
                       let firstMkv = subtitleController.nativeMKVTracks.first(where: { $0.isFrench && !$0.isEffectivelyForced })
                        ?? subtitleController.nativeMKVTracks.first(where: \.isFrench) {
                        activeSelectedSub = nil
                        vlc.disableEmbeddedSubtitles()
                        subtitleController.selectNativeMKVTrack(firstMkv.trackNumber)
                    }
                }
            }
            // Pré-charger les suggestions personnalisées de fin de film / fin de série en arrière-plan
            let rawRecs = await StremioClient.shared.fetchRecommendations(
                for: request.preview,
                apiKey: appState.effectiveTmdbApiKey
            )
            let ranked = appState.rankByUserTaste(rawRecs, excludingKeys: [request.preview.uniqueKey])
            if !ranked.isEmpty {
                endSuggestions = Array(ranked.prefix(8))
            } else {
                endSuggestions = Array(appState.rankByUserTaste(appState.homeRows.flatMap(\.items), excludingKeys: [request.preview.uniqueKey]).prefix(8))
            }
        }
        .onChange(of: vlc.didReachEnd) { _, ended in
            if ended {
                evaluateEndOfPlaybackOverlays(seconds: vlc.durationSeconds, duration: max(vlc.durationSeconds, 180), forceEnd: true)
            }
        }
        #if os(tvOS)
        .onChange(of: showNextEpisodeCard) { _, visible in
            if visible {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    nextEpButtonFocused = true
                }
            }
        }
        .onChange(of: activeSkipSegment?.id) { _, newId in
            if newId != nil && !showControls && !showNextEpisodeCard && !showEndSuggestions {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    skipButtonFocused = true
                }
            } else if newId == nil && !showControls && !showNextEpisodeCard && !showEndSuggestions {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    hiddenRemoteFocus = true
                }
            }
        }
        #endif
        .onChange(of: vlc.isPlaying) { _, playing in
            if playing && showControls {
                scheduleAutoHideControls()
            } else if !playing {
                hideControlsTask?.cancel()
            }
            if !playing {
                persistProgressNow()
            }
            if vlc.bestKnownDurationSeconds > 30 {
                appState.scrobblePlayback(
                    action: playing ? "start" : "pause",
                    item: request.preview,
                    episodeId: activeEpisodeId,
                    position: vlc.bestKnownTimeSeconds,
                    duration: vlc.bestKnownDurationSeconds,
                    canonicalContentId: request.canonicalContentId
                )
            }
        }
        .onChange(of: subtitleController.nativeMKVTracks.count) { _, count in
            if count > 0, activeLanguageMode == .vostfr, !isFrenchOriginalContent,
               !userManuallyPickedSubtitle,
               subtitleController.selectedNativeMKVTrackNumber == nil {
                // Dès que les sous-titres FR complets du MKV sont découverts, les privilégier (synchro parfaite 100 % pour VoiceOver)
                if let frMkv = subtitleController.nativeMKVTracks.first(where: { $0.isFrench && !$0.isEffectivelyForced })
                    ?? subtitleController.nativeMKVTracks.first(where: \.isFrench) {
                    activeSelectedSub = nil
                    vlc.disableEmbeddedSubtitles()
                    subtitleController.isReadingEnabled = appState.autoReadSubtitles
                    subtitleController.selectNativeMKVTrack(frMkv.trackNumber)
                }
            }
        }
        .onDisappear {
            #if os(iOS)
            OrientationLockManager.shared.unlockAll()
            #endif
            appState.isVideoPlayerActive = false
            appState.recordUserActivity()
            persistProgressNow()
            if vlc.bestKnownDurationSeconds > 30 {
                appState.scrobblePlayback(
                    action: "stop",
                    item: request.preview,
                    episodeId: activeEpisodeId,
                    position: vlc.bestKnownTimeSeconds,
                    duration: vlc.bestKnownDurationSeconds,
                    canonicalContentId: request.canonicalContentId
                )
            }
            failoverTask?.cancel()
            hideControlsTask?.cancel()
            subExtractTask?.cancel()
            seekFlashHideTask?.cancel()
            langToastTask?.cancel()
            skipLoadTask?.cancel()
            cancelNextEpisodeCountdown()
            vlc.shutdown()
            subtitleController.detach()
        }
    }

    private func persistProgressNow() {
        // Mode TV en direct ou Bande-annonce : ne jamais enregistrer dans « Reprendre la lecture » !
        if request.isLiveTv || request.isTrailer { return }
        // CRITIQUE : ne jamais écraser l'épisode suivant déjà mis en file d'attente dans « Reprendre la lecture » lors du onDisappear !
        if hasQueuedNextEpisode { return }
        let pos = vlc.bestKnownTimeSeconds
        let dur = vlc.bestKnownDurationSeconds
        if dur > 30, let nextEp = nextEpisode, ((pos / dur >= 0.90) || isEpisodeEndedScreen || showNextEpisodeCard) {
            hasQueuedNextEpisode = true
            if let curId = activeEpisodeId,
               let curEp = request.allEpisodes.first(where: { $0.id == curId }) {
                appState.markEpisodeWatched(
                    item: request.preview,
                    episode: curEp,
                    allEpisodes: request.allEpisodes,
                    canonicalContentId: request.canonicalContentId
                )
            } else {
                appState.queueNextEpisodeInContinueWatching(
                    item: request.preview,
                    nextEpisode: nextEp,
                    canonicalContentId: request.canonicalContentId
                )
            }
            return
        }
        appState.saveProgress(
            item: request.preview,
            episodeId: activeEpisodeId,
            episodeTitle: activeEpisodeTitle,
            position: pos,
            duration: dur,
            canonicalContentId: request.canonicalContentId
        )
    }

    private func toggleControlsOverlay() {
        withAnimation(.easeInOut(duration: 0.22)) {
            showControls.toggle()
        }
        if showControls { scheduleAutoHideControls() }
    }

    private func triggerDoubleTapSeek(_ delta: Int) {
        let targetSec = max(0, min(vlc.currentTimeSeconds + Double(delta), max(vlc.durationSeconds, vlc.currentTimeSeconds + Double(delta))))
        vlc.seek(by: Int32(delta))
        if appState.seekPreviewEnabled && !request.isLiveTv && vlc.durationSeconds > 1 {
            seekPreviewSeconds = targetSec
            seekPreviewHideTask?.cancel()
            seekPreviewHideTask = Task {
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run { seekPreviewSeconds = nil }
            }
        }
        withAnimation(.easeOut(duration: 0.15)) {
            if (delta < 0 && seekFlashDelta < 0) || (delta > 0 && seekFlashDelta > 0) {
                seekFlashDelta += delta
            } else {
                seekFlashDelta = delta
            }
        }
        seekFlashHideTask?.cancel()
        seekFlashHideTask = Task {
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) {
                    seekFlashDelta = 0
                }
            }
        }
    }

    @ViewBuilder
    private func seekFlashBadge(delta: Int) -> some View {
        VStack(spacing: 4) {
            Image(systemName: delta < 0 ? "gobackward.10" : "goforward.10")
                .font(.title2.weight(.semibold))
            Text("\(delta > 0 ? "+" : "")\(delta)s")
                .font(.caption.bold())
        }
        .foregroundStyle(.white)
        .frame(width: 82, height: 82)
        .background(Color.black.opacity(0.62))
        .clipShape(Circle())
    }

    /// Masque automatiquement l'interface du lecteur après 4,5 secondes d'inactivité (même avec VoiceOver actif !)
    private func scheduleAutoHideControls() {
        hideControlsTask?.cancel()
        #if os(tvOS)
        let delayNs: UInt64 = 4_500_000_000
        #else
        let delayNs: UInt64 = 4_000_000_000
        #endif
        hideControlsTask = Task {
            try? await Task.sleep(nanoseconds: delayNs)
            if !Task.isCancelled {
                await MainActor.run {
                    if vlc.isPlaying && !showSourcesSheet && !showAvSheet {
                        withAnimation(.easeOut(duration: 0.25)) {
                            showControls = false
                        }
                    }
                }
            }
        }
    }

    private func ensureMkvVoiceOverSubtitles(for streamStr: String, force: Bool = false) async {
        if !force, activeSubtitles.contains(where: \.isFrench), subtitleController.cuesCount > 0 {
            return
        }
        subtitleController.statusMessage = "Extraction sous-titres FR (MKV)..."
        let extracted = await StremioClient.shared.extractEmbeddedSubtitlesViaGateway(streamURL: streamStr)
        guard !extracted.isEmpty else {
            if subtitleController.cuesCount == 0 {
                subtitleController.statusMessage = "Aucun ST texte MKV trouvé"
            }
            return
        }
        let existingIds = Set(activeSubtitles.map(\.id))
        let fresh = extracted.filter { !existingIds.contains($0.id) }
        if !fresh.isEmpty {
            activeSubtitles.insert(contentsOf: fresh, at: 0)
        }
        let allMkv = extracted
        let preferred = allMkv.first(where: { $0.isFrench && !$0.displayLabel.lowercased().contains("forc") })
            ?? allMkv.first(where: \.isFrench)
            ?? allMkv.first
        if let chosen = preferred, (force || activeSelectedSub == nil || subtitleController.cuesCount == 0) {
            activeSelectedSub = chosen
            vlc.disableEmbeddedSubtitles()
            await subtitleController.load(from: chosen.url, isGrowingVTT: true)
        }
    }

    private func loadNextEpisode(_ ep: VideoEpisode) async {
        guard let base = appState.activeBaseURL else { return }
        guard !isLoadingNextEpisode, ep.id != activeEpisodeId else { return }
        isLoadingNextEpisode = true
        nextEpisodeTransitionGuardUntil = Date().addingTimeInterval(10.0)
        defer { isLoadingNextEpisode = false }

        persistProgressNow()
        // Masquer IMMEDIATEMENT tout encart fin d'épisode AVANT le fetch réseau + arrêter l'ancien flux VLC !
        cancelNextEpisodeCountdown()
        showNextEpisodeCard = false
        isEpisodeEndedScreen = false
        showEndSuggestions = false
        dismissedEndCard = false
        hasQueuedNextEpisode = false
        statusMessage = "Chargement de \(ep.displayTitle)..."
        subExtractTask?.cancel()
        vlc.stop()
        subtitleController.clearSubtitles()

        async let fetchedStreams = try? StremioClient.shared.fetchStreams(base: base, type: request.preview.type, id: ep.id)
        async let fetchedSubs = try? StremioClient.shared.fetchSubtitles(base: base, type: request.preview.type, id: ep.id)

        let rawNewStreams = (await fetchedStreams ?? []).filter { $0.playableURL != nil }
        let newSubs = await fetchedSubs ?? []
        let seasonPeers = request.allEpisodes.filter { ($0.season ?? 1) == (ep.season ?? 1) }
        let screenCaps = StremioClient.DisplayScreenCapabilities.detect()
        let effectivePrefLang: PlaybackLanguageMode = (isFrenchOriginalContent || activeAudioDescMode) ? .vf : activeLanguageMode
        let seriesContId = request.canonicalContentId ?? request.preview.id
        let matchedNextStreams = StremioClient.filterAndSortStreamsForEpisode(
            rawNewStreams,
            targetSeason: ep.season,
            targetEpisode: ep.episode,
            targetTitle: ep.title ?? ep.name,
            seasonPeers: seasonPeers,
            preferredMode: effectivePrefLang,
            originalLanguage: request.originalLanguage,
            subtitles: newSubs,
            screenCaps: screenCaps,
            adaptToScreen: appState.adaptToScreen,
            hideIncompatibleQuality: appState.hideIncompatibleQuality,
            maxQualityPref: appState.maxQualityPref,
            mediaTitle: request.preview.name,
            mediaType: request.preview.type,
            mediaYear: StremioClient.extractYearInt(from: request.preview.releaseInfo),
            seriesId: seriesContId
        )
        let sortedStreams = await StremioClient.shared.filterHealthyStreamsRealtime(
            matchedNextStreams,
            isLiveTv: false,
            maxProbe: 6
        )
        // Garde anti-doublon stricte : ne JAMAIS rejouer une URL vidéo déjà jouée pour un épisode précédent !
        let filteredNonDup = sortedStreams.filter { st in
            guard let u = st.playableURL?.absoluteString else { return false }
            guard let prevEp = playedEpisodeUrls[u] else { return true }
            return prevEp == ep.id
        }
        let newStreams = filteredNonDup.isEmpty ? sortedStreams : filteredNonDup

        guard !newStreams.isEmpty else {
            statusMessage = "Aucun flux trouvé pour \(ep.displayTitle)."
            return
        }

        activeEpisodeId = ep.id
        activeEpisodeTitle = ep.displayTitle
        activeTitle = "\(request.preview.name) — \(ep.displayTitle)"
        activeStreams = newStreams
        activeSubtitles = newSubs
        activeSelectedSub = newSubs.first(where: \.isFrench) ?? newSubs.first
        failedSourceIndices = []
        lastRequestedStartSec = 0
        triedAutoStreamSwitchModes = []
        dismissedSkipIds = []
        apiSkipSegments = []
        dismissedEndCard = false
        hasQueuedNextEpisode = false
        showNextEpisodeCard = false
        isEpisodeEndedScreen = false
        showEndSuggestions = false
        cancelNextEpisodeCountdown()
        if isFrenchOriginalContent {
            activeLanguageMode = .vf
        }

        let bestNextIdx = StremioClient.pickPreferredStreamIndex(
            newStreams,
            mode: activeLanguageMode,
            originalLanguage: request.originalLanguage,
            hasExternalFrenchSubs: newSubs.contains(where: \.isFrench),
            seriesId: seriesContId
        )
        subtitleController.isReadingEnabled = (activeLanguageMode == .vostfr) && !isFrenchOriginalContent && appState.autoReadSubtitles
        playSource(at: bestNextIdx, resetAttempts: true, startAt: 0)
        loadSkipSegmentsForCurrentMedia()
        if activeLanguageMode == .vostfr && !isFrenchOriginalContent, let sub = activeSelectedSub, sub.isFrench {
            await subtitleController.load(from: sub.url)
        }
    }

    private var isPlayerTV: Bool {
        #if os(tvOS)
        return true
        #else
        return false
        #endif
    }

    // MARK: - Mode Box TV Freebox Pop (HUD + EPG Avant/Pendant/Après + Zapping + Contrôle du direct)

    private func startTvClockLoop() {
        tvClockTask?.cancel()
        tvClockTask = Task {
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "fr_FR")
            fmt.dateFormat = "HH:mm"
            while !Task.isCancelled {
                await MainActor.run {
                    tvLiveClockLabel = fmt.string(from: Date())
                }
                try? await Task.sleep(nanoseconds: 15_000_000_000)
            }
        }
    }

    private func seekLiveTvTimeshift(seconds delta: Int32) {
        scheduleAutoHideControls()
        vlc.seek(by: delta)
        let nextOff = max(0, tvTimeshiftOffsetSec - Int(delta))
        tvTimeshiftOffsetSec = nextOff
        let label: String
        if delta <= -60 { label = "\(delta / 60) min" }
        else if delta >= 60 { label = "+\(delta / 60) min" }
        else if delta > 0 { label = "+\(delta)s" }
        else { label = "\(delta)s" }
        presentLangToast("⏪ Contrôle du direct : \(label)")
    }

    private func returnLiveTvToDirect() {
        scheduleAutoHideControls()
        tvTimeshiftOffsetSec = 0
        if currentIndex < activeStreams.count {
            playSource(at: currentIndex, resetAttempts: false, startAt: 0)
        }
        presentLangToast("🔴 Retour au direct")
    }

    private func restartLiveTvFromStart() {
        scheduleAutoHideControls()
        vlc.seek(toSeconds: 0)
        presentLangToast("↺ Reprise au début du tampon")
    }

    private var tvDrawerChannels: [TvChannelItem] {
        let curCh = currentLiveTvChannel ?? request.tvChannel
        if tvDrawerTab == "favs" && !appState.tvFavorites.isEmpty {
            return appState.tvFavorites
        }
        let frOnly = appState.tvChannels.filter { TvCatalogOrganizer.isFrenchHomeChannel($0) }
        let base = frOnly.isEmpty ? appState.tvChannels : frOnly
        if let curCh, !base.contains(where: { $0.uniqueKey == curCh.uniqueKey }) {
            return [curCh] + base
        }
        return base
    }

    private func openTvDrawer() {
        hideControlsTask?.cancel()
        showControls = false
        showTvProgramInfo = false
        tvDrawerProgramStripOpen = false
        tvDrawerProgramIdx = 0
        if appState.tvEpgMap.isEmpty { appState.refreshTvEpg(forceFull: true) }
        let curKey = (currentLiveTvChannel ?? request.tvChannel)?.uniqueKey
        let list = tvDrawerChannels
        let idx = list.firstIndex(where: { $0.uniqueKey == curKey }) ?? 0
        tvDrawerHighlightedIdx = idx
        withAnimation(.easeOut(duration: 0.16)) {
            showTvEpgDrawer = true
        }
    }

    private func confirmTvDrawerSelection() {
        let list = tvDrawerChannels
        guard tvDrawerHighlightedIdx >= 0, tvDrawerHighlightedIdx < list.count else {
            withAnimation(.easeOut(duration: 0.16)) { showTvEpgDrawer = false; tvDrawerProgramStripOpen = false }
            return
        }
        let target = list[tvDrawerHighlightedIdx]
        let curKey = (currentLiveTvChannel ?? request.tvChannel)?.uniqueKey
        withAnimation(.easeOut(duration: 0.16)) {
            showTvEpgDrawer = false
            tvDrawerProgramStripOpen = false
        }
        if target.uniqueKey != curKey {
            zapInPlaceToTvChannel(target)
        }
    }

    #if os(tvOS)
    private func handleTvDrawerMove(_ direction: MoveCommandDirection) {
        let list = tvDrawerChannels
        let curCh = (tvDrawerHighlightedIdx >= 0 && tvDrawerHighlightedIdx < list.count) ? list[tvDrawerHighlightedIdx] : nil
        let upcoming = curCh.flatMap { appState.epgForChannel($0)?.upcomingPrograms() } ?? []
        switch direction {
        case .up:
            if tvDrawerProgramStripOpen {
                withAnimation(.easeOut(duration: 0.15)) { tvDrawerProgramStripOpen = false; tvDrawerProgramIdx = 0 }
            } else if !list.isEmpty {
                tvDrawerHighlightedIdx = (tvDrawerHighlightedIdx + 1) % list.count
            }
        case .down:
            if tvDrawerProgramStripOpen {
                withAnimation(.easeOut(duration: 0.15)) { tvDrawerProgramStripOpen = false; tvDrawerProgramIdx = 0 }
            } else if !list.isEmpty {
                tvDrawerHighlightedIdx = tvDrawerHighlightedIdx > 0 ? tvDrawerHighlightedIdx - 1 : list.count - 1
            }
        case .right:
            if !tvDrawerProgramStripOpen {
                withAnimation(.easeOut(duration: 0.18)) {
                    tvDrawerProgramStripOpen = true
                    tvDrawerProgramIdx = 0
                }
            } else if !upcoming.isEmpty {
                tvDrawerProgramIdx = min(tvDrawerProgramIdx + 1, upcoming.count - 1)
            }
        case .left:
            if tvDrawerProgramStripOpen {
                if tvDrawerProgramIdx > 0 {
                    tvDrawerProgramIdx -= 1
                } else {
                    withAnimation(.easeOut(duration: 0.15)) { tvDrawerProgramStripOpen = false }
                }
            } else {
                if tvDrawerTab == "all" {
                    if !appState.tvFavorites.isEmpty {
                        tvDrawerTab = "favs"
                        let curKey = (currentLiveTvChannel ?? request.tvChannel)?.uniqueKey
                        tvDrawerHighlightedIdx = appState.tvFavorites.firstIndex(where: { $0.uniqueKey == curKey }) ?? 0
                    } else {
                        presentLangToast("Aucun favori TV — ajoutez des chaînes avec ★")
                    }
                } else {
                    tvDrawerTab = "all"
                    let curKey = (currentLiveTvChannel ?? request.tvChannel)?.uniqueKey
                    let frOnly = appState.tvChannels.filter { TvCatalogOrganizer.isFrenchHomeChannel($0) }
                    let base = frOnly.isEmpty ? appState.tvChannels : frOnly
                    tvDrawerHighlightedIdx = base.firstIndex(where: { $0.uniqueKey == curKey }) ?? 0
                }
            }
        @unknown default:
            break
        }
    }
    #endif

    private func zapInPlaceByDelta(_ delta: Int) {
        let list = appState.tvChannels
        guard !list.isEmpty else { return }
        let cur = currentLiveTvChannel ?? request.tvChannel ?? appState.lastTvChannel
        let curIdx = cur.flatMap { c in list.firstIndex(where: { $0.uniqueKey == c.uniqueKey }) } ?? -1
        let nextIdx = curIdx < 0 ? 0 : ((curIdx + delta) % list.count + list.count) % list.count
        zapInPlaceToTvChannel(list[nextIdx])
    }

    private func zapInPlaceToTvChannel(_ ch: TvChannelItem) {
        currentLiveTvChannel = ch
        activeTitle = ch.name
        tvTimeshiftOffsetSec = 0
        showTvProgramInfo = false
        appState.recordLastTvChannel(ch)
        presentLangToast("📺 \(ch.channelNumber > 0 ? "\(ch.channelNumber) • " : "")\(ch.name)")
        withAnimation(.easeOut(duration: 0.16)) {
            showTvEpgDrawer = false
            tvDrawerProgramStripOpen = false
            showControls = true
        }
        scheduleAutoHideControls()
        Task {
            let newStreams = await appState.fetchStreamsForTvChannel(ch)
            await MainActor.run {
                guard currentLiveTvChannel?.uniqueKey == ch.uniqueKey else { return }
                guard !newStreams.isEmpty else {
                    presentLangToast("Aucun flux direct pour \(ch.name)")
                    return
                }
                activeStreams = newStreams
                currentIndex = 0
                playSource(at: 0, resetAttempts: true, startAt: 0)
            }
        }
    }

    // HUD BOX TV OQEE / FREEBOX POP (PHOTO 3 — STRICTEMENT EXCLUSIF AU MODE TV !)
    @ViewBuilder
    private var tvBoxHudOverlay: some View {
        let ch = currentLiveTvChannel ?? request.tvChannel
        let chEpg = appState.epgForChannel(ch)
        let curP = chEpg?.current
        let chBadge = appState.oqeeBadgeForChannel(ch)
        let chLogo = chBadge.logoUrl ?? request.preview.poster
        let isFav = ch.map { appState.isTvFavorite($0) } ?? false
        let isTimeshifted = tvTimeshiftOffsetSec >= 5
        let baseProg = curP?.progressFraction() ?? 0.88
        let dotProgress = isTimeshifted
            ? max(0.08, min(0.96, baseProg - min(0.35, Double(tvTimeshiftOffsetSec) / 3600.0)))
            : max(0.06, min(0.96, baseProg))

        ZStack {
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.70), location: 0.0),
                    .init(color: .clear, location: 0.28),
                    .init(color: .clear, location: 0.56),
                    .init(color: Color.black.opacity(0.88), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // HAUT GAUCHE : Logo rond blanc + Titre programme + Sous-titre | HAUT DROITE : Heure (Photo 3)
                HStack(alignment: .center, spacing: 14) {
                    oqeeChannelCircleBadge(
                        logoUrl: chLogo,
                        channelName: activeTitle,
                        isLightBg: chBadge.isLightBg,
                        ringHex: chBadge.ringColorHex,
                        highlighted: false,
                        size: isPlayerTV ? 58 : 44
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(curP?.title ?? activeTitle)
                            .font(isPlayerTV ? .title3.bold() : .headline.bold())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        let subLine: String = {
                            if let st = curP?.subTitle, !st.isEmpty { return st }
                            if curP != nil { return activeTitle }
                            return (ch?.category.isEmpty == false) ? ch!.category : "TV en direct"
                        }()
                        Text(subLine)
                            .font(isPlayerTV ? .callout : .caption)
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(1)
                    }

                    Spacer()

                    Text(tvLiveClockLabel)
                        .font(isPlayerTV ? .title3.weight(.semibold) : .subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, isPlayerTV ? 44 : 18)
                .padding(.top, isPlayerTV ? 30 : 16)

                Spacer()

                // Encart Infos programme optionnel
                if showTvProgramInfo {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(curP.map { "\($0.title) • \($0.shortRangeLabel())" } ?? activeTitle)
                                .font(.callout.weight(.black))
                                .foregroundStyle(.white)
                            if let desc = curP?.description, !desc.isEmpty {
                                Text(desc)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(4)
                            } else {
                                Text("Chaîne : \(activeTitle) • Diffusion en direct")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            if let nxt = chEpg?.next {
                                Text("À suivre (\(nxt.startTimeLabel())) : \(nxt.title)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color(red: 0.58, green: 0.77, blue: 0.99))
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: 540, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color(red: 0.06, green: 0.07, blue: 0.12).opacity(0.92))
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.18), lineWidth: 1))
                        )
                        Spacer()
                    }
                    .padding(.horizontal, isPlayerTV ? 44 : 18)
                    .padding(.bottom, 14)
                }

                // BAS STYLE OQEE (Photo 3) : Transport -> Barre En direct -> Icônes centrées (Chaînes, Flux TOUJOURS visible, Infos, Favori, Quitter)
                VStack(spacing: isPlayerTV ? 16 : 10) {
                    // Ligne Transport
                    HStack {
                        Button {
                            restartLiveTvFromStart()
                        } label: {
                            Label(isPlayerTV ? "Reprendre du début" : "Début", systemImage: "arrow.counterclockwise")
                                .font(isPlayerTV ? .callout.weight(.semibold) : .caption.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        #if os(tvOS)
                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 14, verticalPadding: 9))
                        #else
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Capsule())
                        #endif

                        Spacer()

                        HStack(spacing: isPlayerTV ? 22 : 12) {
                            Button {
                                seekLiveTvTimeshift(seconds: -10)
                            } label: {
                                Image(systemName: "gobackward.10")
                                    .font(isPlayerTV ? .title3.bold() : .body.bold())
                                    .foregroundStyle(.white)
                                    .frame(width: isPlayerTV ? 46 : 38, height: isPlayerTV ? 46 : 38)
                            }
                            #if os(tvOS)
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, cornerRadius: 999, horizontalPadding: 8, verticalPadding: 8))
                            #else
                            .buttonStyle(.plain)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Circle())
                            #endif

                            Button {
                                _ = vlc.togglePlayPause()
                                scheduleAutoHideControls()
                            } label: {
                                Image(systemName: vlc.isPlaying ? "pause.fill" : "play.fill")
                                    .font(isPlayerTV ? .title2.bold() : .title3.bold())
                                    .foregroundStyle(.black)
                                    .frame(width: isPlayerTV ? 60 : 48, height: isPlayerTV ? 60 : 48)
                                    .background(Color.white)
                                    .clipShape(Circle())
                            }
                            #if os(tvOS)
                            .focused($playButtonFocused)
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: true, accentColor: .white, cornerRadius: 999, horizontalPadding: 4, verticalPadding: 4))
                            #else
                            .buttonStyle(.plain)
                            #endif

                            Button {
                                seekLiveTvTimeshift(seconds: 10)
                            } label: {
                                Image(systemName: "goforward.10")
                                    .font(isPlayerTV ? .title3.bold() : .body.bold())
                                    .foregroundStyle(.white)
                                    .frame(width: isPlayerTV ? 46 : 38, height: isPlayerTV ? 46 : 38)
                            }
                            #if os(tvOS)
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, cornerRadius: 999, horizontalPadding: 8, verticalPadding: 8))
                            #else
                            .buttonStyle(.plain)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Circle())
                            #endif
                        }

                        Spacer()

                        Button {
                            returnLiveTvToDirect()
                        } label: {
                            HStack(spacing: 6) {
                                Text(isPlayerTV ? "Revenir au direct" : "Direct")
                                Image(systemName: "arrow.clockwise")
                            }
                            .font(isPlayerTV ? .callout.weight(.semibold) : .caption.weight(.semibold))
                            .foregroundStyle(.white)
                        }
                        #if os(tvOS)
                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 14, verticalPadding: 9))
                        #else
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Capsule())
                        #endif
                    }

                    // Barre de progression pleine largeur + pastille rouge "En direct" au-dessus du point blanc
                    GeometryReader { geo in
                        let w = max(1, geo.size.width)
                        let dotX = max(18, min(w - 18, w * dotProgress))
                        let badgeHalf: CGFloat = isTimeshifted ? 54 : 32
                        let badgeX = max(badgeHalf, min(w - badgeHalf, dotX))
                        ZStack(alignment: .bottomLeading) {
                            Text(isTimeshifted ? String(format: "Différé -%02d:%02d", tvTimeshiftOffsetSec / 60, tvTimeshiftOffsetSec % 60) : "En direct")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(isTimeshifted ? Color.orange : AppBrandTheme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .position(x: badgeX, y: 10)

                            Capsule()
                                .fill(Color.white.opacity(0.28))
                                .frame(height: 4)
                                .padding(.bottom, 4)

                            Capsule()
                                .fill(Color.white)
                                .frame(width: dotX, height: 4)
                                .padding(.bottom, 4)

                            Circle()
                                .fill(Color.white)
                                .frame(width: 12, height: 12)
                                .position(x: dotX, y: geo.size.height - 6)
                        }
                    }
                    .frame(height: 36)

                    // Horaires gauche / droite + Icônes centrées (Chaînes, Flux TOUJOURS présent, Infos, Favori, Quitter)
                    ZStack {
                        HStack {
                            Text(curP?.startTimeLabel() ?? "Direct")
                                .font(isPlayerTV ? .callout.bold() : .caption.bold())
                                .foregroundStyle(.white)
                            Spacer()
                            Text(curP?.endTimeLabel() ?? tvLiveClockLabel)
                                .font(isPlayerTV ? .callout.bold() : .caption.bold())
                                .foregroundStyle(.white)
                        }

                        HStack(spacing: isPlayerTV ? 14 : 8) {
                            oqeeHudActionPill(icon: "tv", label: "Chaînes", selected: false) {
                                openTvDrawer()
                            }
                            oqeeHudActionPill(
                                icon: "slider.horizontal.3",
                                label: activeStreams.count > 1 ? "Flux (\(activeStreams.count))" : "Flux",
                                selected: false
                            ) {
                                hideControlsTask?.cancel()
                                withAnimation(.easeOut(duration: 0.16)) { showSourcesSheet = true }
                            }
                            oqeeHudActionPill(icon: "info.circle", label: "Infos", selected: showTvProgramInfo) {
                                scheduleAutoHideControls()
                                withAnimation(.easeOut(duration: 0.15)) { showTvProgramInfo.toggle() }
                            }
                            if let ch {
                                oqeeHudActionPill(
                                    icon: isFav ? "star.fill" : "star",
                                    label: "Favori",
                                    selected: isFav,
                                    accent: Color.yellow.opacity(0.85)
                                ) {
                                    appState.toggleTvFavorite(ch)
                                    scheduleAutoHideControls()
                                    presentLangToast(appState.isTvFavorite(ch) ? "⭐ Ajouté aux Favoris" : "Retiré des Favoris")
                                }
                            }
                            oqeeHudActionPill(icon: "xmark", label: "Quitter", selected: false) {
                                tvClockTask?.cancel()
                                dismiss()
                            }
                        }
                    }
                }
                .padding(.horizontal, isPlayerTV ? 44 : 16)
                .padding(.bottom, isPlayerTV ? 28 : 14)
            }
        }
    }

    @ViewBuilder
    private func oqeeHudActionPill(icon: String, label: String, selected: Bool, accent: Color = AppBrandTheme.accent, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.bold())
                if isPlayerTV || label == "Chaînes" || label.hasPrefix("Flux") {
                    Text(label)
                        .font(.caption.bold())
                }
            }
            .foregroundStyle(.white)
            #if !os(tvOS)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(selected ? accent : Color.white.opacity(0.15))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
            #endif
        }
        #if os(tvOS)
        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: selected, accentColor: accent, horizontalPadding: 14, verticalPadding: 8))
        #else
        .buttonStyle(.plain)
        #endif
    }

    // TIROIR GAUCHE CHAÎNES OQEE (PHOTO 1 : ↑/↓ chaînes + ← Favoris/Toutes) + BANDEAU BAS PROGRAMMES À VENIR (PHOTO 2 : →/← programmes)
    @ViewBuilder
    private var tvEpgDrawerOverlay: some View {
        let channels = tvDrawerChannels
        let safeIdx = channels.isEmpty ? 0 : min(max(0, tvDrawerHighlightedIdx), channels.count - 1)
        let highlightedCh = channels.isEmpty ? nil : channels[safeIdx]
        let highlightedEpg = appState.epgForChannel(highlightedCh)
        let highlightedUpcoming = highlightedEpg?.upcomingPrograms() ?? []
        let focusedProg = (tvDrawerProgramIdx >= 0 && tvDrawerProgramIdx < highlightedUpcoming.count)
            ? highlightedUpcoming[tvDrawerProgramIdx]
            : highlightedEpg?.current

        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                #if os(tvOS)
                // Ancre invisible tvOS pour capter ↑ ↓ ← → et OK en continu sans perte de focus
                Button {
                    confirmTvDrawerSelection()
                } label: {
                    Color.clear.frame(width: 2, height: 2)
                }
                .buttonStyle(.plain)
                .focused($tvDrawerRemoteFocused)
                #endif

                // Tap sur la vidéo à droite ferme le tiroir (iOS/iPadOS/macOS)
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.16)) {
                            showTvEpgDrawer = false
                            tvDrawerProgramStripOpen = false
                        }
                    }

                // PANNEAU GAUCHE TRANSLUCIDE STYLE OQEE (Photo 1 & haut-gauche Photo 2)
                VStack(alignment: .leading, spacing: 0) {
                    // En-tête : Favoris  ←  [ Toutes les chaînes ]
                    HStack(spacing: 10) {
                        Button {
                            if !appState.tvFavorites.isEmpty {
                                tvDrawerTab = "favs"
                                tvDrawerHighlightedIdx = 0
                                tvDrawerProgramStripOpen = false
                            } else {
                                presentLangToast("Aucun favori TV — ajoutez des chaînes avec ★")
                            }
                        } label: {
                            Text("Favoris")
                                .font(isPlayerTV ? .callout.bold() : .subheadline.bold())
                                .foregroundStyle(tvDrawerTab == "favs" ? .white : .white.opacity(0.72))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(tvDrawerTab == "favs" ? Color.white.opacity(0.22) : Color.clear)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Text(tvDrawerTab == "all" ? "←" : "→")
                            .font(.callout.bold())
                            .foregroundStyle(.white.opacity(0.85))

                        Button {
                            tvDrawerTab = "all"
                            tvDrawerProgramStripOpen = false
                            let curKey = (currentLiveTvChannel ?? request.tvChannel)?.uniqueKey
                            let frOnly = appState.tvChannels.filter { TvCatalogOrganizer.isFrenchHomeChannel($0) }
                            let base = frOnly.isEmpty ? appState.tvChannels : frOnly
                            tvDrawerHighlightedIdx = base.firstIndex(where: { $0.uniqueKey == curKey }) ?? 0
                        } label: {
                            Text("Toutes les chaînes")
                                .font(isPlayerTV ? .callout.bold() : .subheadline.bold())
                                .foregroundStyle(tvDrawerTab == "all" ? .white : .white.opacity(0.72))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(tvDrawerTab == "all" ? Color.white.opacity(0.22) : Color.clear)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        if !isPlayerTV {
                            Button {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    showTvEpgDrawer = false
                                    tvDrawerProgramStripOpen = false
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.callout.bold())
                                    .foregroundStyle(.white)
                                    .frame(width: 30, height: 30)
                                    .background(Color.white.opacity(0.14))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 14)

                    // Liste verticale des chaînes en ordre ascendant vers le haut (001 en bas, 002 au-dessus, 003, 004... EXACT Photo 1 & 2 !)
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 4) {
                                ForEach(Array(channels.enumerated()).reversed(), id: \.element.uniqueKey) { idx, ch in
                                    let isSelected = idx == safeIdx
                                    let chNum = ch.channelNumber > 0 ? ch.channelNumber : (idx + 1)
                                    let chNumLabel = String(format: "%03d - %@", chNum, ch.name)
                                    let itemEpg = appState.epgForChannel(ch)
                                    let itemProg = itemEpg?.current
                                    let itemBadge = appState.oqeeBadgeForChannel(ch)
                                    let itemLogo = itemBadge.logoUrl

                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(spacing: 14) {
                                            oqeeChannelCircleBadge(
                                                logoUrl: itemLogo,
                                                channelName: ch.name,
                                                isLightBg: itemBadge.isLightBg,
                                                ringHex: itemBadge.ringColorHex,
                                                highlighted: isSelected,
                                                size: isPlayerTV ? 52 : 42
                                            )

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(itemProg?.title ?? ch.name)
                                                    .font(isPlayerTV ? .callout.bold() : .subheadline.bold())
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                Text(chNumLabel)
                                                    .font(isPlayerTV ? .subheadline : .caption)
                                                    .foregroundStyle(.white.opacity(0.72))
                                                    .lineLimit(1)
                                            }

                                            Spacer()

                                            if !isPlayerTV && isSelected {
                                                Button {
                                                    confirmTvDrawerSelection()
                                                } label: {
                                                    Text("Voir")
                                                        .font(.caption2.bold())
                                                        .foregroundStyle(.white)
                                                        .padding(.horizontal, 10)
                                                        .padding(.vertical, 5)
                                                        .background(AppBrandTheme.accent)
                                                        .clipShape(Capsule())
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }

                                        // Photo 1 : Vignette 16:9 du programme en cours sous la chaîne sélectionnée + flèche →
                                        if isSelected && !tvDrawerProgramStripOpen {
                                            HStack(alignment: .center, spacing: 10) {
                                                Spacer().frame(width: isPlayerTV ? 60 : 50)
                                                oqeeProgramCard(
                                                    program: itemProg,
                                                    channel: ch,
                                                    logoUrl: itemLogo,
                                                    isCurrent: true,
                                                    isFocused: true,
                                                    width: isPlayerTV ? 220 : 172,
                                                    height: isPlayerTV ? 124 : 96
                                                )
                                                .onTapGesture {
                                                    withAnimation(.easeOut(duration: 0.18)) {
                                                        tvDrawerProgramStripOpen = true
                                                        tvDrawerProgramIdx = 0
                                                    }
                                                }
                                                Spacer()
                                                Button {
                                                    withAnimation(.easeOut(duration: 0.18)) {
                                                        tvDrawerProgramStripOpen = true
                                                        tvDrawerProgramIdx = 0
                                                    }
                                                } label: {
                                                    Image(systemName: "arrow.right")
                                                        .font(.callout.bold())
                                                        .foregroundStyle(.white)
                                                        .frame(width: 36, height: 36)
                                                        .background(Color.white.opacity(0.14))
                                                        .clipShape(Circle())
                                                }
                                                .buttonStyle(.plain)
                                            }
                                            .padding(.top, 2)
                                        }

                                        Rectangle()
                                            .fill(Color.white.opacity(0.16))
                                            .frame(height: 0.7)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(isSelected ? Color.white.opacity(0.12) : Color.clear)
                                    )
                                    .id(ch.uniqueKey)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        if isSelected {
                                            confirmTvDrawerSelection()
                                        } else {
                                            tvDrawerHighlightedIdx = idx
                                            tvDrawerProgramIdx = 0
                                        }
                                    }
                                }
                            }
                            .padding(.bottom, 6)
                        }
                        .onAppear {
                            if let cur = highlightedCh {
                                proxy.scrollTo(cur.uniqueKey, anchor: .bottom)
                            }
                        }
                        .onChange(of: safeIdx) { _, _ in
                            if let cur = highlightedCh {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    proxy.scrollTo(cur.uniqueKey, anchor: .center)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, isPlayerTV ? 28 : 14)
                .padding(.top, isPlayerTV ? 26 : 16)
                .padding(.bottom, tvDrawerProgramStripOpen ? 8 : 18)
                .frame(
                    width: geo.size.width * (isPlayerTV ? 0.44 : 0.88),
                    height: geo.size.height * (tvDrawerProgramStripOpen ? 0.68 : 1.0),
                    alignment: .topLeading
                )
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.08, green: 0.09, blue: 0.13).opacity(0.94), Color(red: 0.10, green: 0.11, blue: 0.15).opacity(0.88)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )

                // PHOTO 2 : BANDEAU HORIZONTAL PLEINE LARGEUR EN BAS AVEC LES PROGRAMMES EN COURS & À VENIR (flèche droite → / gauche ←)
                if tvDrawerProgramStripOpen, let hCh = highlightedCh {
                    let hLogo = appState.bestLogoForChannel(hCh)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Text(
                                focusedProg.map {
                                    "\(tvDrawerProgramIdx == 0 ? "EN COURS" : "À SUIVRE") • \($0.shortRangeLabel()) • \($0.title)"
                                } ?? "\(hCh.name) • Programmes à venir"
                            )
                            .font(isPlayerTV ? .callout.bold() : .caption.bold())
                            .foregroundStyle(.white)
                            .lineLimit(1)

                            if let st = focusedProg?.subTitle, !st.isEmpty {
                                Text(st)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.72))
                                    .lineLimit(1)
                            }

                            Spacer()

                            if !isPlayerTV {
                                Button {
                                    withAnimation(.easeOut(duration: 0.16)) { tvDrawerProgramStripOpen = false }
                                } label: {
                                    Text("← Chaînes")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Color.white.opacity(0.16))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        ScrollViewReader { pProxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: isPlayerTV ? 16 : 10) {
                                    if !highlightedUpcoming.isEmpty {
                                        ForEach(Array(highlightedUpcoming.enumerated()), id: \.offset) { pIdx, prog in
                                            oqeeProgramCard(
                                                program: prog,
                                                channel: hCh,
                                                logoUrl: hLogo,
                                                isCurrent: pIdx == 0,
                                                isFocused: pIdx == tvDrawerProgramIdx,
                                                width: isPlayerTV ? 236 : 172,
                                                height: isPlayerTV ? 132 : 98
                                            )
                                            .id(pIdx)
                                            .onTapGesture {
                                                if pIdx == tvDrawerProgramIdx || pIdx == 0 {
                                                    confirmTvDrawerSelection()
                                                } else {
                                                    tvDrawerProgramIdx = pIdx
                                                }
                                            }
                                        }
                                    } else {
                                        oqeeProgramCard(
                                            program: nil,
                                            channel: hCh,
                                            logoUrl: hLogo,
                                            isCurrent: true,
                                            isFocused: true,
                                            width: isPlayerTV ? 236 : 172,
                                            height: isPlayerTV ? 132 : 98
                                        )
                                        .onTapGesture { confirmTvDrawerSelection() }
                                    }
                                }
                            }
                            .onChange(of: tvDrawerProgramIdx) { _, newIdx in
                                withAnimation(.easeOut(duration: 0.15)) {
                                    pProxy.scrollTo(newIdx, anchor: .center)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, isPlayerTV ? 32 : 14)
                    .padding(.vertical, isPlayerTV ? 18 : 12)
                    .frame(width: geo.size.width, alignment: .leading)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.06, green: 0.07, blue: 0.11).opacity(0.88), Color(red: 0.04, green: 0.05, blue: 0.08).opacity(0.98)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func oqeeChannelCircleBadge(
        logoUrl: String?,
        channelName: String,
        isLightBg: Bool,
        ringHex: UInt32,
        highlighted: Bool,
        size: CGFloat
    ) -> some View {
        let r = Double((ringHex >> 16) & 0xFF) / 255.0
        let g = Double((ringHex >> 8) & 0xFF) / 255.0
        let b = Double(ringHex & 0xFF) / 255.0
        let ringColor = Color(red: r, green: g, blue: b)
        ZStack {
            Circle().fill(isLightBg ? Color.white : Color(red: 0.11, green: 0.13, blue: 0.19))
            if let logoStr = logoUrl, let url = URL(string: logoStr) {
                AsyncImage(url: url) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFit().padding(5)
                    } else {
                        Text(String(channelName.prefix(3)).uppercased())
                            .font(.caption2.weight(.black))
                            .foregroundStyle(isLightBg ? Color.black : Color.white)
                    }
                }
            } else {
                Text(String(channelName.prefix(3)).uppercased())
                    .font(.caption2.weight(.black))
                    .foregroundStyle(isLightBg ? Color.black : Color.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(ringColor, lineWidth: highlighted ? 3.0 : 2.2))
    }

    @ViewBuilder
    private func oqeeProgramCard(
        program: TvEpgProgram?,
        channel: TvChannelItem,
        logoUrl: String?,
        isCurrent: Bool,
        isFocused: Bool,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [Color(red: 0.11, green: 0.16, blue: 0.28), Color(red: 0.07, green: 0.09, blue: 0.15), Color(red: 0.17, green: 0.08, blue: 0.14)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let artStr = program?.iconUrl, !artStr.isEmpty, let artUrl = URL(string: artStr) {
                AsyncImage(url: artUrl) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    }
                }
            } else if let logoStr = logoUrl, let lUrl = URL(string: logoStr) {
                AsyncImage(url: lUrl) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFit()
                            .frame(width: width * 0.48, height: height * 0.44)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: Color.black.opacity(0.25), location: 0.45),
                    .init(color: Color.black.opacity(0.88), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(isCurrent ? "EN DIRECT" : (program?.startTimeLabel() ?? "À suivre"))
                        .font(.system(size: 9, weight: .black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(isCurrent ? AppBrandTheme.accent : Color.black.opacity(0.70))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    Spacer()
                }
                Spacer()
                Text(program?.title ?? channel.name)
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let prog = program {
                    Text(prog.shortRangeLabel())
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.78))
                }
                if isCurrent, let prog = program {
                    GeometryReader { pGeo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.28))
                            Capsule()
                                .fill(AppBrandTheme.accent)
                                .frame(width: pGeo.size.width * prog.progressFraction())
                        }
                    }
                    .frame(height: 3)
                }
            }
            .padding(8)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(isFocused ? Color.white : Color.white.opacity(0.18), lineWidth: isFocused ? 2.5 : 1)
        )
    }

    /// Charge en arrière-plan les segments IntroDB + AniSkip (qui se fusionnent aussi avec les chapitres MKV VLCKit).
    private func loadSkipSegmentsForCurrentMedia() {
        skipLoadTask?.cancel()
        let contentId = request.preview.id
        let contentType = request.preview.type
        let epId = activeEpisodeId
        let dur = vlc.durationSeconds
        skipLoadTask = Task {
            let segs = await SkipSegmentService.shared.fetchSegments(
                contentId: contentId,
                contentType: contentType,
                episodeId: epId,
                durationSeconds: dur
            )
            guard !Task.isCancelled else { return }
            await MainActor.run {
                apiSkipSegments = segs
            }
        }
    }

    /// Action strictement manuelle : saute à la fin de l'intro, du récap ou de l'outro uniquement lorsque l'utilisateur clique.
    private func skipSegmentManually(_ seg: SkipSegment) {
        dismissedSkipIds.insert(seg.id)
        let target: Double
        if vlc.durationSeconds > 5 {
            target = min(seg.endSeconds, max(0, vlc.durationSeconds - 2))
        } else {
            target = seg.endSeconds
        }
        vlc.seek(toSeconds: target)
    }

    private func cancelNextEpisodeCountdown() {
        nextEpisodeCountdownTask?.cancel()
        nextEpisodeCountdownTask = nil
    }

    /// L'utilisateur choisit « Regarder le générique » : masque la carte et laisse finir tranquillement le générique.
    private func watchCreditsNow() {
        cancelNextEpisodeCountdown()
        dismissedEndCard = true
        withAnimation(.easeOut(duration: 0.2)) {
            showNextEpisodeCard = false
            isEpisodeEndedScreen = false
            showEndSuggestions = false
        }
    }

    /// Ferme le lecteur et ramène directement sur l'écran d'Accueil (zéro enchaînement involontaire).
    /// Si l'épisode est terminé (>= 88 % ou écran de fin), place automatiquement l'épisode suivant dans « Reprendre la lecture » !
    private func returnToHomeFromPlayer() {
        let dur = max(vlc.bestKnownDurationSeconds, 1)
        let frac = vlc.bestKnownTimeSeconds / dur
        if let nextEp = nextEpisode, (isEpisodeEndedScreen || showNextEpisodeCard || frac >= 0.88) {
            hasQueuedNextEpisode = true
            if let curId = activeEpisodeId,
               let curEp = request.allEpisodes.first(where: { $0.id == curId }) {
                appState.markEpisodeWatched(
                    item: request.preview,
                    episode: curEp,
                    allEpisodes: request.allEpisodes,
                    canonicalContentId: request.canonicalContentId
                )
            } else {
                appState.queueNextEpisodeInContinueWatching(
                    item: request.preview,
                    nextEpisode: nextEp,
                    canonicalContentId: request.canonicalContentId
                )
            }
        } else {
            persistProgressNow()
        }
        cancelNextEpisodeCountdown()
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            appState.requestReturnToHome()
        }
    }

    private func openSuggestedTitle(_ item: MetaPreview) {
        persistProgressNow()
        cancelNextEpisodeCountdown()
        appState.pendingDeepLink = DeepLinkTarget(preview: item, episodeId: nil, autoPlay: false)
        dismiss()
    }

    private var isCurrentShortEpisode: Bool {
        !request.isLiveTv && nextEpisode != nil && vlc.durationSeconds > 15 && vlc.durationSeconds < 600
    }

    private var shouldAutoAdvanceNext: Bool {
        appState.autoPlayNextEpisode || (appState.autoPlayShortEpisodes && isCurrentShortEpisode)
    }

    private func evaluateEndOfPlaybackOverlays(seconds: Double, duration: Double, forceEnd: Bool = false) {
        if request.isLiveTv { return }
        if isLoadingNextEpisode || Date() < nextEpisodeTransitionGuardUntil { return }
        let realDur = vlc.durationSeconds > 15 ? vlc.durationSeconds : duration
        let shortEp = nextEpisode != nil && realDur > 15 && realDur < 600
        let autoAdvance = appState.autoPlayNextEpisode || (appState.autoPlayShortEpisodes && shortEp)

        // RÈGLE UNIVERSELLE : l'enchaînement automatique ne se déclenche JAMAIS avant la fin COMPLÈTE du flux (`forceEnd == true`).
        // Même si l'utilisateur avait cliqué « Regarder le générique », une fois la fin complète atteinte, l'épisode suivant démarre !
        if forceEnd {
            if let nextEp = nextEpisode {
                hasQueuedNextEpisode = true
                if let curId = activeEpisodeId,
                   let curEp = request.allEpisodes.first(where: { $0.id == curId }) {
                    appState.markEpisodeWatched(
                        item: request.preview,
                        episode: curEp,
                        allEpisodes: request.allEpisodes,
                        canonicalContentId: request.canonicalContentId
                    )
                } else {
                    appState.queueNextEpisodeInContinueWatching(
                        item: request.preview,
                        nextEpisode: nextEp,
                        canonicalContentId: request.canonicalContentId
                    )
                }
                cancelNextEpisodeCountdown()
                if autoAdvance {
                    showNextEpisodeCard = false
                    isEpisodeEndedScreen = false
                    Task { await loadNextEpisode(nextEp) }
                    return
                }
                if showNextEpisodeCard && isEpisodeEndedScreen { return }
                withAnimation(.easeOut(duration: 0.22)) {
                    showControls = false
                    showEndSuggestions = false
                    isEpisodeEndedScreen = true
                    showNextEpisodeCard = true
                }
            } else if !showEndSuggestions {
                withAnimation(.easeOut(duration: 0.22)) {
                    showControls = false
                    showNextEpisodeCard = false
                    showEndSuggestions = true
                }
            }
            return
        }

        guard !dismissedEndCard, !showNextEpisodeCard, !showEndSuggestions else { return }
        guard duration > 15 else { return }
        let remaining = max(0, duration - seconds)
        let outroSeg = combinedSkipSegments.first(where: { $0.kind == .outro })

        let shouldTrigger: Bool
        if shortEp {
            // Série à épisodes courts (< 10 min, ex. Kaamelott) : carte cliquable sans JAMAIS couper avant la fin complète
            if let outro = outroSeg {
                shouldTrigger = seconds >= outro.startSeconds || remaining <= 8
            } else {
                shouldTrigger = remaining <= 8 && seconds > 10
            }
        } else if duration <= 120 {
            shouldTrigger = false
        } else if let outro = outroSeg {
            if outro.endSeconds < duration - 12 {
                shouldTrigger = seconds >= outro.endSeconds || remaining <= 20
            } else {
                shouldTrigger = seconds >= outro.startSeconds
            }
        } else if nextEpisode != nil {
            shouldTrigger = remaining <= 45 && seconds > 60
        } else {
            let threshold: Double = (request.preview.type == "movie") ? 75 : 40
            shouldTrigger = remaining <= threshold && seconds > 60
        }
        guard shouldTrigger else { return }

        if nextEpisode != nil {
            cancelNextEpisodeCountdown()
            withAnimation(.easeOut(duration: 0.25)) {
                showControls = false
                isEpisodeEndedScreen = false
                showNextEpisodeCard = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.25)) {
                showControls = false
                showEndSuggestions = true
            }
        }
    }

    private func startNextEpisodeCountdownIfEnabled(for nextEp: VideoEpisode, shortEpisode: Bool = false) {
        let allowed = appState.autoPlayNextEpisode || (appState.autoPlayShortEpisodes && shortEpisode)
        guard allowed else {
            cancelNextEpisodeCountdown()
            return
        }
        let startSec = shortEpisode ? 3 : 10
        nextEpisodeCountdown = startSec
        cancelNextEpisodeCountdown()
        nextEpisodeCountdownTask = Task {
            for remainingSec in stride(from: startSec - 1, through: 0, by: -1) {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    let stillAllowed = appState.autoPlayNextEpisode || (appState.autoPlayShortEpisodes && shortEpisode)
                    guard showNextEpisodeCard && stillAllowed else { return }
                    nextEpisodeCountdown = remainingSec
                    if remainingSec == 0 {
                        showNextEpisodeCard = false
                        isEpisodeEndedScreen = false
                        Task { await loadNextEpisode(nextEp) }
                    }
                }
            }
        }
    }

    private func presentLangToast(_ msg: String) {
        withAnimation(.easeOut(duration: 0.15)) { langToastText = msg }
        langToastTask?.cancel()
        langToastTask = Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.25)) { langToastText = "" }
            }
        }
    }

    private func findAlternativeStreamForMode(_ mode: PlaybackLanguageMode) -> Int? {
        StremioClient.findAlternativeStreamIndex(
            activeStreams,
            currentIndex: currentIndex,
            mode: mode,
            originalLanguage: request.originalLanguage,
            hasExternalFrenchSubs: activeSubtitles.contains(where: \.isFrench)
        )
    }

    /// Applique immédiatement le choix VF ou VOSTFR (toutes langues VO) :
    /// - En VF : audio français + coupure automatique de TOUS les sous-titres (visuels + VoiceOver)
    /// - En VOSTFR : vraie VO (japonais, coréen, anglais, espagnol...) + sous-titres FR VoiceOver
    /// - Si la piste manque sur ce flux : tente d'abord une bascule auto vers un flux MULTI/VOSTFR/VF,
    ///   sinon ouvre automatiquement le sélecteur manuel Audio & Sous-titres style Netflix !
    private func scoreAdCandidate(_ s: StremioStream) -> Int {
        let txt = "\(s.name ?? "") \(s.title ?? "") \(s.description ?? "")".lowercased()
        var score = 0
        if txt.range(of: "(?i)(?:\\b(?:ad|audiodescription|audio[\\s._-]*description)\\b|\\[\\s*ad\\s*\\])", options: .regularExpression) != nil { score += 200 }
        if txt.contains("nf") || txt.contains("netflix") || txt.contains("dsnp") || txt.contains("disney") || txt.contains("amzn") || txt.contains("web-dl") || txt.contains("webdl") { score += 70 }
        if txt.contains("multi") || txt.contains("vff") || txt.contains("truefrench") || txt.contains("french") { score += 45 }
        if txt.contains("1080p") || txt.contains("720p") { score += 20 }
        if txt.contains("vostfr") && !txt.contains("multi") { score -= 40 }
        return score
    }

    @MainActor
    private func toggleAudioDescriptionMode() async {
        if activeAudioDescMode {
            activeAudioDescMode = false
            pendingAdAudioIndex = nil
            appState.setPreferredAudioDesc(false, for: request.preview, canonicalId: request.canonicalContentId)
            let pref = appState.preferredLanguageMode(for: request.preview, canonicalId: request.canonicalContentId)
            applyPlayerLanguageMode(pref, showToast: false, allowStreamFallback: true)
            presentLangToast("Audiodescription désactivée")
            return
        }
        activeAudioDescMode = true
        activeLanguageMode = .vf
        appState.setPreferredAudioDesc(true, for: request.preview, canonicalId: request.canonicalContentId)
        appState.setPreferredLanguageMode(.vf, for: request.preview, canonicalId: request.canonicalContentId)
        applySubtitleStateForMode(.vf)
        if let adTrack = vlc.selectFrenchAudioDescriptionIfAvailable() {
            presentLangToast("Audiodescription FR activée — \(adTrack.name)")
            return
        }
        await activateAudioDescriptionFromCloud()
    }

    @MainActor
    private func activateAudioDescriptionFromCloud() async {
        guard !isSearchingAudioDesc else { return }
        let candidates: [(idx: Int, url: String, score: Int)] = activeStreams.enumerated().compactMap { i, st in
            guard let u = st.playableURL?.absoluteString, u.hasPrefix("http") else { return nil }
            return (i, u, scoreAdCandidate(st))
        }.sorted { $0.score > $1.score }.prefix(14).map { $0 }

        guard !candidates.isEmpty else {
            activeAudioDescMode = false
            appState.setPreferredAudioDesc(false, for: request.preview, canonicalId: request.canonicalContentId)
            presentLangToast("Aucune source disponible pour l'audiodescription")
            return
        }

        isSearchingAudioDesc = true
        presentLangToast("Recherche directe Audiodescription FR (\(candidates.count) sources)…")
        defer { isSearchingAudioDesc = false }

        // 1) Scanner natif direct sur l'appareil (Range: 0-262143 EBML/MP4 — 0 serveur cloud, illimité !)
        if let hit = await AudioDescHeaderScanner.shared.findFrenchAudioDesc(urls: candidates.map(\.url)),
           hit.streamIndex >= 0, hit.streamIndex < candidates.count {
            let targetIdx = candidates[hit.streamIndex].idx
            pendingAdAudioIndex = hit.audioIndex
            presentLangToast("Audiodescription FR trouvée (source #\(targetIdx + 1)) — bascule…")
            playSource(at: targetIdx, resetAttempts: false, startAt: vlc.currentTimeSeconds)
            return
        }

        // 2) Repli passerelle cloud uniquement si le scan direct n'a rien trouvé
        if let endpoint = URL(string: "https://pinceflix-edge-gateway.pinceflix-ezio.workers.dev/hls/find-ad") {
            do {
                var req = URLRequest(url: endpoint)
                req.httpMethod = "POST"
                req.timeoutInterval = 14
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject: ["urls": candidates.map(\.url), "lang": "fr"])
                let (data, _) = try await URLSession.shared.data(for: req)
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   (json["found"] as? Bool) == true,
                   let relIdx = json["streamIndex"] as? Int,
                   relIdx >= 0, relIdx < candidates.count {
                    let targetIdx = candidates[relIdx].idx
                    pendingAdAudioIndex = json["audioIndex"] as? Int
                    presentLangToast("Audiodescription FR trouvée (source #\(targetIdx + 1)) — bascule…")
                    playSource(at: targetIdx, resetAttempts: false, startAt: vlc.currentTimeSeconds)
                    return
                }
            } catch {}
        }

        activeAudioDescMode = false
        appState.setPreferredAudioDesc(false, for: request.preview, canonicalId: request.canonicalContentId)
        presentLangToast("Aucune audiodescription FR trouvée parmi \(candidates.count) sources")
    }

    private func applyPlayerLanguageMode(_ mode: PlaybackLanguageMode, showToast: Bool = false, allowStreamFallback: Bool = false) {
        // Mode Bande-annonce : bascule fluide entre les flux « Bande-annonce VF » (sans ST) et « Bande-annonce VO » (VOSTFR + ST FR / VoiceOver) !
        if request.isTrailer {
            var targetIdx: Int? = nil
            for (i, st) in activeStreams.enumerated() {
                let blob = "\(st.name ?? "") \(st.title ?? "") \(st.description ?? "")".uppercased()
                if mode == .vf {
                    if blob.contains("VF") { targetIdx = i; break }
                } else {
                    if blob.contains("VO") && !blob.contains("VF") { targetIdx = i; break }
                }
            }
            guard let tIdx = targetIdx else {
                if showToast {
                    presentLangToast(
                        mode == .vf
                            ? "Aucune bande-annonce VF publiée — VOSTFR actif"
                            : "Aucune bande-annonce VO séparée disponible"
                    )
                }
                return
            }
            appState.setPreferredLanguageMode(mode, for: request.preview, canonicalId: request.canonicalContentId)
            activeLanguageMode = mode
            if mode == .vf {
                activeSelectedSub = nil
                vlc.disableEmbeddedSubtitles()
                subtitleController.isReadingEnabled = false
                subtitleController.clearSubtitles()
            } else {
                vlc.disableEmbeddedSubtitles()
                subtitleController.resetSpokenTracking()
                subtitleController.isReadingEnabled = appState.autoReadSubtitles
                if let frExt = activeSubtitles.first(where: \.isFrench) ?? activeSubtitles.first {
                    activeSelectedSub = frExt
                    Task { await subtitleController.load(from: frExt.url, isGrowingVTT: false) }
                }
            }
            if tIdx != currentIndex {
                playSource(at: tIdx, resetAttempts: false, startAt: 0)
            }
            if showToast {
                presentLangToast(
                    mode == .vf
                        ? "Bande-annonce VF (sans sous-titres)"
                        : "Bande-annonce VOSTFR (sous-titres FR)"
                )
            }
            return
        }

        appState.setPreferredLanguageMode(mode, for: request.preview, canonicalId: request.canonicalContentId)
        if mode == .vostfr && activeAudioDescMode {
            activeAudioDescMode = false
            pendingAdAudioIndex = nil
            appState.setPreferredAudioDesc(false, for: request.preview, canonicalId: request.canonicalContentId)
        }
        let result = vlc.applyLanguageMode(mode)
        if !result.matchedRequested && allowStreamFallback && !triedAutoStreamSwitchModes.contains(mode) {
            if let altIdx = findAlternativeStreamForMode(mode) {
                triedAutoStreamSwitchModes.insert(mode)
                activeLanguageMode = mode
                presentLangToast(
                    mode == .vostfr
                        ? "Piste VO absente → bascule auto sur flux MULTI/VOSTFR..."
                        : "Piste VF absente → bascule auto sur flux MULTI/VF..."
                )
                playSource(at: altIdx, resetAttempts: false, startAt: vlc.currentTimeSeconds)
                return
            }
        }

        applySubtitleStateForMode(result.applied)
        if !result.matchedRequested && showToast {
            avSheetFallbackNotice = mode == .vf
                ? "Aucune piste VF trouvée automatiquement sur cette source. Sélectionnez votre audio et vos sous-titres manuellement (ou changez de source) :"
                : "La piste VO exacte (\(request.originalLanguage?.uppercased() ?? "VO")) n'a pas été trouvée automatiquement. Sélectionnez votre audio et vos sous-titres manuellement :"
            showAvSheet = true
            return
        }
        if showToast {
            let msg: String
            if result.applied == .vf {
                msg = "VF — \(result.audioName.isEmpty ? "Français" : result.audioName) (sous-titres coupés)"
            } else {
                msg = "VOSTFR — \(result.audioName.isEmpty ? "VO" : result.audioName) + Sous-titres FR"
            }
            presentLangToast(msg)
        }
    }

    private func applySubtitleStateForMode(_ mode: PlaybackLanguageMode) {
        let effectiveMode: PlaybackLanguageMode = isFrenchOriginalContent ? .vf : mode
        activeLanguageMode = effectiveMode
        userManuallyPickedSubtitle = false
        if effectiveMode == .vf {
            activeSelectedSub = nil
            vlc.disableEmbeddedSubtitles()
            subtitleController.isReadingEnabled = false
            subtitleController.clearSubtitles()
        } else {
            vlc.disableEmbeddedSubtitles()
            subtitleController.resetSpokenTracking()
            subtitleController.isReadingEnabled = appState.autoReadSubtitles
            // 1) Priorité absolue aux sous-titres français COMPLETS extraits du MKV (synchro 100 % exacte pour VoiceOver)
            if let frMkv = subtitleController.nativeMKVTracks.first(where: { $0.isFrench && !$0.isEffectivelyForced })
                ?? subtitleController.nativeMKVTracks.first(where: \.isFrench) {
                activeSelectedSub = nil
                subtitleController.selectNativeMKVTrack(frMkv.trackNumber)
                return
            }
            // 2) En attendant la fin du scan MKV (ou si MKV sans piste texte FR) : sous-titre FR externe AIOStreams / OpenSubtitles
            if let frExt = activeSubtitles.first(where: \.isFrench) {
                activeSelectedSub = frExt
                Task { await subtitleController.load(from: frExt.url, isGrowingVTT: frExt.id.hasPrefix("mkv_")) }
            }
        }
    }

    private func playSource(at idx: Int, resetAttempts: Bool, startAt: Double = 0) {
        failoverTask?.cancel()
        guard idx >= 0, idx < activeStreams.count else {
            return
        }
        guard activeStreams[idx].isSafeDirectStream(allowHttpLiveTv: request.isLiveTv),
              let url = activeStreams[idx].playableURL else {
            failedSourceIndices.insert(idx)
            switchToNextSource(manual: false, reason: "bloqué (Anti-P2P/HTTPS)")
            return
        }

        if resetAttempts {
            failedSourceIndices = []
        }
        scrubPreviewExtractor.reset()
        // Toujours masquer l'encart fin d'épisode dès le lancement d'une nouvelle source + garde anti-réapparition 6,5 s !
        cancelNextEpisodeCountdown()
        showNextEpisodeCard = false
        isEpisodeEndedScreen = false
        showEndSuggestions = false
        dismissedEndCard = false
        nextEpisodeTransitionGuardUntil = Date().addingTimeInterval(6.5)
        if let epId = activeEpisodeId {
            playedEpisodeUrls[url.absoluteString] = epId
        }
        lastRequestedStartSec = max(0, startAt)
        currentIndex = idx
        triedCount = resetAttempts ? 1 : (triedCount + 1)
        userManuallyPickedSubtitle = false
        let stream = activeStreams[idx]
        if !request.isLiveTv {
            appState.saveLastUsedStream(stream, for: request.preview, canonicalId: request.canonicalContentId)
        }
        statusMessage = "Source \(idx + 1)/\(activeStreams.count) • \(stream.displayName)"

        let wantVOSTFR = (activeLanguageMode == .vostfr) && !isFrenchOriginalContent
        // Direct Play AllDebrid CDN (URL déjà pré-résolue sans sauts 302 !) — 100 % bande passante pour VLCKit à t=0
        let directUrl = request.isLiveTv ? url : StremioClient.shared.cachedDirectURL(for: url)
        vlc.play(
            url: directUrl,
            startAtSeconds: startAt,
            languageMode: wantVOSTFR ? .vostfr : .vf,
            hasExternalSubtitles: true,
            audioDelayMs: appState.audioDelayMs,
            headphoneMode: appState.headphoneAudioMode,
            originalLanguage: request.originalLanguage,
            isAnimation: request.isAnimation
        )

        // Décaler l'ouverture du flux MKV sous-titres de 450 ms (jamais en Live TV) pour laisser 100 % du débit au 1er frame vidéo,
        // tout en conservant l'extraction complète MKV + Voix HD FR / VoiceOver !
        if !request.isLiveTv && !isFrenchOriginalContent {
            let expectedIdx = idx
            let rawUrlForSubs = url
            Task {
                let resolvedSubUrl = await StremioClient.shared.resolveDirectAllDebridURL(for: rawUrlForSubs, allowHttpLiveTv: false)
                try? await Task.sleep(nanoseconds: 450_000_000)
                await MainActor.run {
                    guard currentIndex == expectedIdx else { return }
                    subtitleController.startNativeMKVStream(
                        url: resolvedSubUrl,
                        autoSelectIfNoExternalFR: wantVOSTFR,
                        onAutoSelected: { [weak vlc] in
                            vlc?.disableEmbeddedSubtitles()
                        }
                    )
                }
            }
        }

        failoverTask = Task {
            for _ in 0..<13 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                if Task.isCancelled { return }
                let outcome = await MainActor.run { () -> String in
                    if vlc.didFail { return "failed" }
                    if vlc.isPlaying && vlc.currentTimeSeconds > 0.3 { return "playing" }
                    return "loading"
                }
                if outcome == "failed" {
                    await MainActor.run { switchToNextSource(manual: false, reason: "en échec") }
                    return
                }
                if outcome == "playing" {
                    let okStream = await MainActor.run { activeStreams.indices.contains(currentIndex) ? activeStreams[currentIndex] : nil }
                    StremioClient.reportStreamSuccess(okStream?.url, stream: okStream)
                    if !request.isLiveTv && request.preview.type != "movie" {
                        StremioClient.saveWorkingSeriesStream(seriesId: request.canonicalContentId ?? request.preview.id, stream: okStream)
                    }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if !Task.isCancelled {
                        await MainActor.run { statusMessage = "" }
                    }
                    return
                }
            }

            if !Task.isCancelled {
                await MainActor.run {
                    if vlc.currentTimeSeconds < 0.3 {
                        switchToNextSource(manual: false, reason: "trop lent à démarrer")
                    } else {
                        statusMessage = ""
                    }
                }
            }
        }
    }

    private func switchToNextSource(manual: Bool, reason: String = "en échec") {
        guard activeStreams.count > 1 else {
            statusMessage = "Source indisponible."
            return
        }
        let resumeAt = vlc.currentTimeSeconds > 5 ? vlc.currentTimeSeconds : lastRequestedStartSec
        if manual {
            let nextIdx = (currentIndex + 1) % activeStreams.count
            playSource(at: nextIdx, resetAttempts: true, startAt: resumeAt)
            return
        }

        let maxAttempts = min(activeStreams.count, 10)
        if triedCount >= maxAttempts {
            statusMessage = "Aucune source compatible lisible (\(maxAttempts) testées). Ouvrez Sources."
            return
        }

        failedSourceIndices.insert(currentIndex)
        if activeStreams.indices.contains(currentIndex) {
            let curSt = activeStreams[currentIndex]
            StremioClient.reportStreamFailure(curSt.url, reason: reason, stream: curSt)
        }
        let modeLabel = activeAudioDescMode ? "Audiodescription FR" : (activeLanguageMode == .vostfr ? "VOSTFR" : "VF")
        guard let nextIdx = StremioClient.pickNextCompatibleStreamIndex(
            activeStreams,
            excludedIndices: failedSourceIndices,
            mode: activeLanguageMode,
            originalLanguage: request.originalLanguage,
            hasExternalFrenchSubs: activeSubtitles.contains(where: \.isFrench),
            wantAudioDesc: activeAudioDescMode
        ) else {
            statusMessage = "Aucune autre source \(modeLabel) lisible. Ouvrez Sources."
            return
        }

        let msg = "Flux #\(currentIndex + 1) \(reason) → essai #\(nextIdx + 1) (\(modeLabel))..."
        statusMessage = msg
        presentLangToast(msg)
        playSource(at: nextIdx, resetAttempts: false, startAt: resumeAt)
    }

    private func formatTime(_ secs: Double) -> String {
        let total = max(0, Int(secs))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    private var centerSpacing: CGFloat {
        #if os(tvOS)
        return 56
        #else
        return 34
        #endif
    }

    private var centerIconSize: CGFloat {
        #if os(tvOS)
        return 32
        #else
        return 24
        #endif
    }

    private var playIconSize: CGFloat {
        #if os(tvOS)
        return 42
        #else
        return 32
        #endif
    }

    private var playButtonSize: CGFloat {
        #if os(tvOS)
        return 92
        #else
        return 74
        #endif
    }

    private var baseSubtitlePointSize: CGFloat {
        #if os(tvOS)
        return 36
        #else
        return 19
        #endif
    }

    private var subtitleBottomPadding: CGFloat {
        #if os(tvOS)
        return 58
        #else
        return 28
        #endif
    }
}

#if os(tvOS)
/// Capteur télécommande UIKit totalement transparent pour tvOS quand le HUD est masqué :
/// Intercepte Clic central (Select), Menu/Retour, Play/Pause et Flèches sans afficher aucun halo ni écran blanc.
private struct TVRemoteHiddenCatcher: UIViewControllerRepresentable {
    let onShowHud: () -> Void
    let onPlayPause: () -> Void
    let onSeek: (Int) -> Void
    let onHoldSpeedChanged: (Bool) -> Void
    let onExitPlayer: () -> Void

    func makeUIViewController(context: Context) -> TVRemoteHiddenVC {
        let vc = TVRemoteHiddenVC()
        vc.onShowHud = onShowHud
        vc.onPlayPause = onPlayPause
        vc.onSeek = onSeek
        vc.onHoldSpeedChanged = onHoldSpeedChanged
        vc.onExitPlayer = onExitPlayer
        return vc
    }

    func updateUIViewController(_ uiViewController: TVRemoteHiddenVC, context: Context) {
        uiViewController.onShowHud = onShowHud
        uiViewController.onPlayPause = onPlayPause
        uiViewController.onSeek = onSeek
        uiViewController.onHoldSpeedChanged = onHoldSpeedChanged
        uiViewController.onExitPlayer = onExitPlayer
    }

    final class TVRemoteHiddenVC: UIViewController {
        var onShowHud: (() -> Void)?
        var onPlayPause: (() -> Void)?
        var onSeek: ((Int) -> Void)?
        var onHoldSpeedChanged: ((Bool) -> Void)?
        var onExitPlayer: (() -> Void)?
        private var installedRecognizers: [UIGestureRecognizer] = []
        private weak var attachedWindow: UIWindow?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isOpaque = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            installRecognizersIfNeeded()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            onHoldSpeedChanged?(false)
            removeRecognizers()
        }

        private func installRecognizersIfNeeded() {
            guard installedRecognizers.isEmpty, let targetView = view.window ?? view else { return }
            attachedWindow = view.window

            let selectLong = UILongPressGestureRecognizer(target: self, action: #selector(handleSelectLongPress(_:)))
            selectLong.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
            selectLong.minimumPressDuration = 0.35

            let selectTap = UITapGestureRecognizer(target: self, action: #selector(handleShow))
            selectTap.allowedPressTypes = [
                NSNumber(value: UIPress.PressType.select.rawValue),
                NSNumber(value: UIPress.PressType.upArrow.rawValue),
                NSNumber(value: UIPress.PressType.downArrow.rawValue)
            ]
            selectTap.require(toFail: selectLong)

            let menuTap = UITapGestureRecognizer(target: self, action: #selector(handleMenuExit))
            menuTap.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
            menuTap.cancelsTouchesInView = true

            let ppTap = UITapGestureRecognizer(target: self, action: #selector(handlePlayPause))
            ppTap.allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
            ppTap.cancelsTouchesInView = true

            let leftTap = UITapGestureRecognizer(target: self, action: #selector(handleLeft))
            leftTap.allowedPressTypes = [NSNumber(value: UIPress.PressType.leftArrow.rawValue)]

            let rightTap = UITapGestureRecognizer(target: self, action: #selector(handleRight))
            rightTap.allowedPressTypes = [NSNumber(value: UIPress.PressType.rightArrow.rawValue)]

            let recs: [UIGestureRecognizer] = [selectLong, selectTap, menuTap, ppTap, leftTap, rightTap]
            for r in recs {
                if r !== ppTap && r !== menuTap { r.cancelsTouchesInView = false }
                targetView.addGestureRecognizer(r)
            }
            installedRecognizers = recs
        }

        private func removeRecognizers() {
            guard !installedRecognizers.isEmpty else { return }
            let targetView = attachedWindow ?? view
            for r in installedRecognizers {
                targetView?.removeGestureRecognizer(r)
            }
            installedRecognizers = []
            attachedWindow = nil
        }

        @objc private func handleSelectLongPress(_ gr: UILongPressGestureRecognizer) {
            if gr.state == .began {
                onHoldSpeedChanged?(true)
            } else if gr.state == .ended || gr.state == .cancelled || gr.state == .failed {
                onHoldSpeedChanged?(false)
            }
        }
        @objc private func handleShow() { onShowHud?() }
        @objc private func handleMenuExit() { onExitPlayer?() }
        @objc private func handlePlayPause() { onPlayPause?() }
        @objc private func handleLeft() { onSeek?(-10) }
        @objc private func handleRight() { onSeek?(10) }
    }
}
#endif

// MARK: - Carte Distribution & Page Personnalité / Filmographie complète FR

struct CastAvatarCardView: View {
    let member: CastMember
    let isTV: Bool

    private var imgSize: CGFloat { isTV ? 110 : 76 }
    private var cardW: CGFloat { isTV ? 132 : 90 }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: imgSize, height: imgSize)

                if let urlStr = member.photoUrl, !urlStr.isEmpty {
                    CachedAsyncImage(urlString: urlStr) {
                        Text(String(member.name.prefix(1)).uppercased())
                            .font(isTV ? .title.bold() : .headline.bold())
                            .foregroundStyle(.white)
                    }
                    .frame(width: imgSize, height: imgSize)
                    .clipShape(Circle())
                } else {
                    Text(String(member.name.prefix(1)).uppercased())
                        .font(isTV ? .title.bold() : .headline.bold())
                        .foregroundStyle(.white)
                }
            }
            .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1.5))

            Text(member.name)
                .font(isTV ? .caption.bold() : .caption2.bold())
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(width: cardW)

            let sub = (member.character?.isEmpty == false ? member.character! : member.roleFr)
            if !sub.isEmpty {
                Text(sub)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: cardW)
            }
        }
        .padding(4)
    }
}

struct PersonDetailView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismissPerson
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSizeClass
    #endif
    let person: CastMember

    @State private var profile: PersonProfile?
    @State private var isLoading = true
    @State private var filter: String = "all"
    @State private var bioExpanded = false

    private var isTV: Bool {
        #if os(tvOS)
        return true
        #else
        return false
        #endif
    }

    private var columns: [GridItem] {
        #if os(tvOS)
        return [GridItem(.adaptive(minimum: appState.posterCardSize.tvWidth), spacing: 26)]
        #else
        return [GridItem(.adaptive(minimum: appState.posterCardSize.iphoneWidth), spacing: 14)]
        #endif
    }

    private var allCredits: [PersonCredit] { profile?.filmography ?? [] }
    private var movieCount: Int { allCredits.filter { $0.preview.type == "movie" }.count }
    private var seriesCount: Int { allCredits.filter { $0.preview.type != "movie" }.count }
    private var visibleCredits: [PersonCredit] {
        switch filter {
        case "movie": return allCredits.filter { $0.preview.type == "movie" }
        case "series": return allCredits.filter { $0.preview.type != "movie" }
        default: return allCredits
        }
    }

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // En-tête cinéma style fiche film/série : fond portrait flouté + portrait centré sous la safe area + pilules + bio pliable 4 lignes
                    let photo = profile?.photoUrl ?? person.photoUrl
                    let displayName = profile?.name ?? person.name
                    let roleTxt = StremioClient.translateJobToFrench((profile?.professionFr ?? person.roleFr).isEmpty ? "Réalisateur" : (profile?.professionFr ?? person.roleFr))
                    let totalWorks = profile?.directorBuckets?.totalDirectedCount ?? allCredits.count
                    let photoW: CGFloat = isTV ? 176 : 134
                    let photoH: CGFloat = isTV ? 220 : 170

                    ZStack {
                        if let photo, !photo.isEmpty {
                            CachedAsyncImage(urlString: photo) {
                                Color.clear
                            }
                            .scaledToFill()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .blur(radius: 26)
                            .opacity(0.32)
                            .clipped()
                        }
                        LinearGradient(
                            stops: [
                                .init(color: Color(red: 0.05, green: 0.05, blue: 0.07).opacity(0.35), location: 0.0),
                                .init(color: Color(red: 0.05, green: 0.05, blue: 0.07).opacity(0.84), location: 0.65),
                                .init(color: Color(red: 0.05, green: 0.05, blue: 0.07), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )

                        VStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 18)
                                    .fill(Color.white.opacity(0.10))
                                    .frame(width: photoW, height: photoH)
                                if let photo, !photo.isEmpty {
                                    CachedAsyncImage(urlString: photo) {
                                        Text(String(displayName.prefix(1)).uppercased())
                                            .font(.largeTitle.bold())
                                            .foregroundStyle(.white)
                                    }
                                    .scaledToFill()
                                    .frame(width: photoW, height: photoH, alignment: .top)
                                    .clipShape(RoundedRectangle(cornerRadius: 18))
                                } else {
                                    Text(String(displayName.prefix(1)).uppercased())
                                        .font(.largeTitle.bold())
                                        .foregroundStyle(.white)
                                }
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 18)
                                    .stroke(Color.white.opacity(0.24), lineWidth: 1.5)
                            )
                            .shadow(color: .black.opacity(0.55), radius: 18, y: 10)

                            Text(displayName)
                                .font(isTV ? .largeTitle.bold() : .title.bold())
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)

                            HStack(spacing: 8) {
                                if !roleTxt.isEmpty {
                                    Text(roleTxt)
                                        .font(.caption.bold())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(AppBrandTheme.accent.opacity(0.26), in: Capsule())
                                        .overlay(Capsule().stroke(AppBrandTheme.accent.opacity(0.65), lineWidth: 1))
                                }
                                if totalWorks > 0 {
                                    Text("🎬 \(totalWorks) \(totalWorks > 1 ? "œuvres" : "œuvre")")
                                        .font(.caption.bold())
                                        .foregroundStyle(.white.opacity(0.92))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(Color.white.opacity(0.11), in: Capsule())
                                        .overlay(Capsule().stroke(Color.white.opacity(0.20), lineWidth: 1))
                                }
                            }

                            if let birth = profile?.birthInfoFr, !birth.isEmpty {
                                Text(birth)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.72))
                                    .multilineTextAlignment(.center)
                            }

                            if let bio = profile?.biographyFr?.trimmingCharacters(in: .whitespacesAndNewlines), !bio.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(bio)
                                        .font(isTV ? .callout : .subheadline)
                                        .foregroundStyle(.white.opacity(0.88))
                                        .lineSpacing(3)
                                        .lineLimit(bioExpanded ? nil : 4)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    if bio.count > 220 || bioExpanded {
                                        Button(bioExpanded ? "Voir moins" : "Voir plus") {
                                            withAnimation(.easeInOut(duration: 0.22)) {
                                                bioExpanded.toggle()
                                            }
                                        }
                                        #if os(tvOS)
                                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 14, verticalPadding: 6))
                                        #else
                                        .font(.caption.bold())
                                        .foregroundStyle(AppBrandTheme.accent)
                                        .buttonStyle(.plain)
                                        #endif
                                    }
                                }
                                .frame(maxWidth: 760)
                                .padding(.top, 4)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, isTV ? 42 : 18)
                        .padding(.top, isTV ? 36 : 24)
                        .padding(.bottom, 16)
                    }
                    .frame(maxWidth: .infinity)
                    .clipped()

                    if isLoading {
                        HStack(spacing: 12) {
                            ProgressView().tint(AppBrandTheme.accent)
                            Text("Chargement de la biographie et filmographie complète en français...")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, isTV ? 42 : 16)
                    } else if let buckets = profile?.directorBuckets {
                        VStack(alignment: .leading, spacing: 18) {
                            Text("Filmographie complète de réalisation (\(buckets.totalDirectedCount))")
                                .font(isTV ? .title2.bold() : .headline.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, isTV ? 42 : 16)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    Button("Tout (\(buckets.totalDirectedCount))") { filter = "all" }
                                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: filter == "all", horizontalPadding: 15, verticalPadding: 8))
                                    if !buckets.features.isEmpty {
                                        Button("Longs-métrages (\(buckets.features.count))") { filter = "features" }
                                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: filter == "features", horizontalPadding: 15, verticalPadding: 8))
                                    }
                                    if !buckets.mediums.isEmpty {
                                        Button("Moyens-métrages (\(buckets.mediums.count))") { filter = "mediums" }
                                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: filter == "mediums", horizontalPadding: 15, verticalPadding: 8))
                                    }
                                    if !buckets.shorts.isEmpty {
                                        Button("Courts-métrages (\(buckets.shorts.count))") { filter = "shorts" }
                                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: filter == "shorts", horizontalPadding: 15, verticalPadding: 8))
                                    }
                                    if !buckets.series.isEmpty {
                                        Button("Séries (\(buckets.series.count))") { filter = "series" }
                                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: filter == "series", horizontalPadding: 15, verticalPadding: 8))
                                    }
                                    if !buckets.sagas.isEmpty {
                                        Button("Sagas (\(buckets.sagas.count))") { filter = "sagas" }
                                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: filter == "sagas", horizontalPadding: 15, verticalPadding: 8))
                                    }
                                }
                                .padding(.horizontal, isTV ? 42 : 16)
                                .padding(.vertical, 4)
                            }
                            #if os(tvOS)
                            .focusSection()
                            #endif

                            if (filter == "all" || filter == "features") && !buckets.features.isEmpty {
                                directorBucketSection(title: "🎬 Longs-métrages (\(buckets.features.count))", items: buckets.features)
                            }
                            if (filter == "all" || filter == "mediums") && !buckets.mediums.isEmpty {
                                directorBucketSection(title: "🎞️ Moyens-métrages (\(buckets.mediums.count))", items: buckets.mediums)
                            }
                            if (filter == "all" || filter == "shorts") && !buckets.shorts.isEmpty {
                                directorBucketSection(title: "📽️ Courts-métrages (\(buckets.shorts.count))", items: buckets.shorts)
                            }
                            if (filter == "all" || filter == "series") && !buckets.series.isEmpty {
                                directorBucketSection(title: "📺 Séries & Mini-séries réalisés (\(buckets.series.count))", items: buckets.series)
                            }
                            if (filter == "all" || filter == "sagas") && !buckets.sagas.isEmpty {
                                VStack(alignment: .leading, spacing: 14) {
                                    Text("🔗 Sagas & franchises associées (Suggestions)")
                                        .font(isTV ? .title3.bold() : .headline.bold())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, isTV ? 42 : 16)
                                    ForEach(buckets.sagas) { saga in
                                        VStack(alignment: .leading, spacing: 8) {
                                            Text("\(saga.sagaName) — en lien avec « \(saga.sourceWorkTitle) »")
                                                .font(.caption.bold())
                                                .foregroundStyle(AppBrandTheme.accent)
                                                .padding(.horizontal, isTV ? 42 : 16)
                                            directorCreditsGrid(saga.items)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.bottom, 40)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Filmographie complète (\(allCredits.count))")
                                .font(isTV ? .title2.bold() : .headline.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, isTV ? 42 : 16)

                            if !allCredits.isEmpty {
                                HStack(spacing: 10) {
                                    Button("Tout (\(allCredits.count))") { filter = "all" }
                                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: filter == "all", horizontalPadding: 16, verticalPadding: 8))
                                    Button("Films (\(movieCount))") { filter = "movie" }
                                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: filter == "movie", horizontalPadding: 16, verticalPadding: 8))
                                    Button("Séries (\(seriesCount))") { filter = "series" }
                                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: filter == "series", horizontalPadding: 16, verticalPadding: 8))
                                }
                                .padding(.horizontal, isTV ? 42 : 16)

                                directorCreditsGrid(visibleCredits)
                                    .padding(.bottom, 40)
                            } else {
                                Text("Aucune œuvre trouvée pour cette personnalité.")
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, isTV ? 42 : 16)
                            }
                        }
                    }
                }
            }
            #if os(iOS)
            HStack(spacing: 0) {
                Color.clear
                    .frame(width: hSizeClass == .regular ? 44 : 22)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { dismissPerson() }
                    .accessibilityLabel("Fermer la fiche")
                Spacer()
                Color.clear
                    .frame(width: hSizeClass == .regular ? 44 : 22)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { dismissPerson() }
                    .accessibilityLabel("Fermer la fiche")
            }
            .ignoresSafeArea(edges: .vertical)
            #endif
        }
        #if os(iOS)
        .navigationTitle(profile?.name ?? person.name)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: person.id) {
            isLoading = true
            filter = "all"
            bioExpanded = false
            profile = await StremioClient.shared.fetchPersonDetail(for: person, apiKey: appState.effectiveTmdbApiKey)
            isLoading = false
        }
    }

    @ViewBuilder
    private func directorBucketSection(title: String, items: [PersonCredit]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(isTV ? .title3.bold() : .headline.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, isTV ? 42 : 16)
            directorCreditsGrid(items)
        }
    }

    @ViewBuilder
    private func directorCreditsGrid(_ items: [PersonCredit]) -> some View {
        LazyVGrid(columns: columns, spacing: 20) {
            ForEach(items) { credit in
                let rtLabel = credit.runtimeMinutes > 0 ? "\(credit.runtimeMinutes) min" : nil
                let note = [credit.year, rtLabel ?? credit.roleFr].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " • ")
                NavigationLink(destination: DetailView(preview: credit.preview)) {
                    PosterCardView(item: credit.preview, subtitleNote: note.isEmpty ? nil : note)
                }
                #if os(tvOS)
                .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 10))
                #else
                .buttonStyle(.plain)
                #endif
            }
        }
        .padding(.horizontal, isTV ? 42 : 16)
        #if os(tvOS)
        .focusSection()
        #endif
    }
}
