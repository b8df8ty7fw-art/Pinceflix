import SwiftUI

/// Texte à défilement continu lent et fluide (gauche <-> droite) dès que le titre dépasse la largeur de l'affiche.
struct MarqueeText: View {
    let text: String
    let font: Font
    let color: Color
    let containerWidth: CGFloat
    var active: Bool = true

    @State private var textWidth: CGFloat = 0
    @State private var animate = false

    private var overflow: CGFloat {
        max(0, textWidth - containerWidth)
    }

    var body: some View {
        if !active {
            Text(text)
                .font(font)
                .foregroundStyle(color)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: containerWidth, alignment: .leading)
        } else {
            ZStack(alignment: .leading) {
                Text(text)
                    .font(font)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .background(
                        GeometryReader { geo in
                            Color.clear
                                .onAppear { updateWidth(geo.size.width) }
                                .onChange(of: text) { _, _ in updateWidth(geo.size.width) }
                        }
                    )
                    .offset(x: animate && overflow > 2 ? -(overflow + 8) : 0)
                    .animation(
                        overflow > 2
                            ? Animation.linear(duration: max(3.0, Double(overflow) / 24.0))
                                .delay(0.8)
                                .repeatForever(autoreverses: true)
                            : .default,
                        value: animate
                    )
            }
            .frame(width: containerWidth, alignment: .leading)
            .clipped()
        }
    }

    private func updateWidth(_ w: CGFloat) {
        textWidth = w
        if w > containerWidth + 2 {
            animate = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                animate = true
            }
        } else {
            animate = false
        }
    }
}

struct PosterCardView: View {
    @EnvironmentObject var appState: AppState
    let item: MetaPreview
    var progress: Double? = nil
    var subtitleNote: String? = nil
    var onRemoveFromContinueWatching: (() -> Void)? = nil

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSizeClass
    #else
    @Environment(\.isFocused) private var cardIsFocused
    #endif

    var body: some View {
        let isWatched = appState.isMediaWatched(item: item)
        let itemRating = appState.rating(for: item)
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                CachedAsyncImage(urlString: item.poster) {
                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .overlay(
                            Image(systemName: "film")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                        )
                }
                .frame(width: posterWidth, height: posterHeight)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                if let rating = item.imdbRating, !rating.isEmpty {
                    Text("IMDb \(rating)")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.78))
                        .foregroundStyle(.yellow)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .padding(6)
                }

                if isWatched || itemRating != nil {
                    HStack(spacing: 4) {
                        if itemRating == .liked {
                            Image(systemName: "hand.thumbsup.fill")
                                .font(.system(size: badgeIconSize, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: badgeCircleSize, height: badgeCircleSize)
                                .background(Color(red: 0.08, green: 0.50, blue: 0.24).opacity(0.92))
                                .clipShape(Circle())
                                .overlay(Circle().stroke(Color.white.opacity(0.75), lineWidth: 1))
                        } else if itemRating == .disliked {
                            Image(systemName: "hand.thumbsdown.fill")
                                .font(.system(size: badgeIconSize, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: badgeCircleSize, height: badgeCircleSize)
                                .background(Color(red: 0.72, green: 0.11, blue: 0.11).opacity(0.92))
                                .clipShape(Circle())
                                .overlay(Circle().stroke(Color.white.opacity(0.75), lineWidth: 1))
                        }
                        if isWatched {
                            Image(systemName: "checkmark")
                                .font(.system(size: badgeCheckSize, weight: .black))
                                .foregroundStyle(.white)
                                .frame(width: badgeCircleSize, height: badgeCircleSize)
                                .background(Color(red: 0.09, green: 0.64, blue: 0.29).opacity(0.95))
                                .clipShape(Circle())
                                .overlay(Circle().stroke(Color.white.opacity(0.92), lineWidth: 1.2))
                        }
                    }
                    .padding(6)
                    .frame(width: posterWidth, height: posterHeight, alignment: .topTrailing)
                }

                if let progress, progress > 0 {
                    VStack {
                        Spacer()
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.white.opacity(0.28))
                                Rectangle()
                                    .fill(Color(red: 0.90, green: 0.04, blue: 0.08))
                                    .frame(width: geo.size.width * min(max(progress, 0.05), 1.0))
                            }
                        }
                        .frame(height: 5)
                    }
                    .frame(width: posterWidth, height: posterHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }

            #if os(tvOS)
            MarqueeText(
                text: item.name,
                font: .caption.weight(.semibold),
                color: .white,
                containerWidth: posterWidth,
                active: cardIsFocused
            )
            #else
            MarqueeText(
                text: item.name,
                font: .caption.weight(.semibold),
                color: .white,
                containerWidth: posterWidth,
                active: item.name.count > 18
            )
            #endif

            let effectiveNote = (subtitleNote?.isEmpty == false)
                ? subtitleNote
                : StremioClient.formatFrenchDate(item.releaseInfo)
            if let effectiveNote, !effectiveNote.isEmpty {
                Text(effectiveNote)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: posterWidth, alignment: .leading)
            }
        }
        .contextMenu {
            let isFav = appState.isFavorite(item)
            let isWatched = appState.isMediaWatched(item: item)
            let inContinue = appState.isInWatchHistory(item)
            Button {
                appState.toggleFavorite(item)
            } label: {
                Label(isFav ? "Retirer de Ma liste" : "Ajouter à Ma liste", systemImage: isFav ? "bookmark.slash" : "bookmark.fill")
            }
            Button {
                if isWatched {
                    appState.unmarkMovieWatched(item: item)
                } else {
                    appState.markMovieWatched(item: item)
                }
            } label: {
                Label(isWatched ? "Retirer de « Déjà vu »" : "Marquer comme déjà vu", systemImage: isWatched ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
            }
            if inContinue {
                Button(role: .destructive) {
                    if let customRemove = onRemoveFromContinueWatching {
                        customRemove()
                    } else {
                        appState.removeFromWatchHistory(item)
                    }
                } label: {
                    Label("Supprimer de « Reprendre la lecture »", systemImage: "trash")
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityTitle)
    }

    private var accessibilityTitle: String {
        var parts = [item.name]
        if appState.isMediaWatched(item: item) { parts.append("Déjà vu") }
        if let r = appState.rating(for: item) {
            parts.append(r == .liked ? "Aimé" : "Pas aimé")
        }
        if let subtitleNote, !subtitleNote.isEmpty { parts.append(subtitleNote) }
        if let year = item.releaseInfo, !year.isEmpty { parts.append(year) }
        if let rating = item.imdbRating, !rating.isEmpty { parts.append("Note IMDb \(rating)") }
        if let progress, progress > 0 { parts.append("\(Int(progress * 100)) pour cent visionné") }
        return parts.joined(separator: ", ")
    }

    private var badgeCircleSize: CGFloat {
        #if os(tvOS)
        return 30
        #else
        return 22
        #endif
    }

    private var badgeIconSize: CGFloat {
        #if os(tvOS)
        return 14
        #else
        return 10
        #endif
    }

    private var badgeCheckSize: CGFloat {
        #if os(tvOS)
        return 16
        #else
        return 12
        #endif
    }

    private var posterWidth: CGFloat {
        #if os(tvOS)
        return appState.posterCardSize.tvWidth
        #else
        return hSizeClass == .regular ? appState.posterCardSize.ipadWidth : appState.posterCardSize.iphoneWidth
        #endif
    }

    private var posterHeight: CGFloat {
        posterWidth * 1.5
    }
}

struct Top10RankCardView: View {
    @EnvironmentObject var appState: AppState
    let rank: Int
    let item: MetaPreview

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSizeClass
    #endif

    private var posterHeight: CGFloat {
        #if os(tvOS)
        return appState.posterCardSize.tvWidth * 1.5
        #else
        let w = hSizeClass == .regular ? appState.posterCardSize.ipadWidth : appState.posterCardSize.iphoneWidth
        return w * 1.5
        #endif
    }

    private var numFontSize: CGFloat {
        #if os(tvOS)
        return rank >= 10 ? 96 : 132
        #else
        return rank >= 10 ? 64 : 88
        #endif
    }

    private var numWidth: CGFloat {
        #if os(tvOS)
        return rank >= 10 ? 98 : 74
        #else
        return rank >= 10 ? 66 : 50
        #endif
    }

    var body: some View {
        HStack(alignment: .top, spacing: -14) {
            ZStack(alignment: .bottomTrailing) {
                let s = "\(rank)"
                let f = Font.system(size: numFontSize, weight: .black, design: .rounded)
                // Contour blanc-argenté net (4 directions) + cœur sombre façon Top 10 Netflix
                Group {
                    Text(s).font(f).foregroundStyle(Color.white.opacity(0.78)).offset(x: -2, y: 0)
                    Text(s).font(f).foregroundStyle(Color.white.opacity(0.78)).offset(x: 2, y: 0)
                    Text(s).font(f).foregroundStyle(Color.white.opacity(0.78)).offset(x: 0, y: -2)
                    Text(s).font(f).foregroundStyle(Color.white.opacity(0.78)).offset(x: 0, y: 2)
                    Text(s).font(f).foregroundStyle(Color(red: 0.08, green: 0.08, blue: 0.12))
                }
                .tracking(rank >= 10 ? -6 : 0)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            .frame(width: numWidth, height: posterHeight, alignment: .bottomTrailing)

            PosterCardView(item: item)
        }
    }
}

struct HomeView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.openURL) private var openURL
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSizeClass
    #else
    @Environment(\.isFocused) private var cardIsFocused
    #endif
    @State private var heroIndex: Int = 0
    @State private var heroManualResetNonce: Int = 0
    @State private var showTvUpdateInfo: Bool = false
    @State private var didAppearHomeOnce: Bool = false
    #if os(tvOS)
    @FocusState private var heroFocusTarget: String?
    @FocusState private var focusedHomeCardId: String?
    #endif

    var body: some View {
        #if os(tvOS)
        homeContent
        #else
        NavigationStack {
            homeContent
        }
        #endif
    }

    private var homeContent: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()

            VStack(spacing: 0) {
                #if os(iOS)
                // Sur iPhone / iPad / Mac : barre supérieure persistante avec avatar profil tout en haut à droite
                HStack {
                    PinceflixBrandView(height: 28)
                    Spacer()
                    TopBarProfileButton()
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 6)
                #endif

                    if appState.activeProfile == nil {
                        Spacer()
                        VStack(spacing: 16) {
                            Text("Ajoutez votre lien manifest.json AIOStreams ou connectez Nuvio pour commencer.")
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                        }
                        Spacer()
                    } else if appState.isLoadingHome && appState.homeRows.isEmpty {
                        Spacer()
                        ProgressView("Chargement des catalogues...")
                            .tint(.red)
                            .foregroundStyle(.white)
                        Spacer()
                    } else if let err = appState.errorMessage, appState.homeRows.isEmpty {
                        Spacer()
                        VStack(spacing: 14) {
                            Text("Erreur de chargement")
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("Réessayer") {
                                Task { await appState.refreshHome() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                        }
                        Spacer()
                    } else {
                        ScrollViewReader { scrollProxy in
                            ScrollView {
                                // L'en-tête Hero reste hors LazyVStack pour ne jamais être démonté au défilement :
                                // remonter à la télécommande retrouve toujours les dernières sorties sans sauter par-dessus !
                                VStack(alignment: .leading, spacing: 26) {
                                    // Ancre absolue en haut de l'Accueil pour que le carrousel Hero remonte entièrement
                                    Color.clear
                                        .frame(height: 1)
                                        .id("home_top_anchor")

                                    // Bannière directe de mise à jour disponible dès l'accueil (sans passer par Réglages)
                                    if let newVer = appState.availableUpdateVersion, !appState.updateDismissedForSession {
                                        homeUpdateBanner(version: newVer)
                                            .padding(.horizontal)
                                    }

                                    // Carrousel Hero évolutif plein écran gauche-droite (dernières sorties cinéma & plateformes streaming)
                                    if !appState.heroSlides.isEmpty {
                                        heroCarouselSection()
                                            .padding(.horizontal)
                                            .id("home_hero_anchor")
                                    } else if let hero = appState.homeHero {
                                        heroBanner(hero, badge: nil)
                                            .padding(.horizontal)
                                            .id("home_hero_anchor")
                                    }

                                    LazyVStack(alignment: .leading, spacing: 26) {

                            // Ligne « Reprendre la lecture »
                            if !appState.continueWatchingItems.isEmpty {
                                continueWatchingRowSection
                                    .id("home_row_cw")
                            }

                            // Top 10 des films en France aujourd'hui (toutes plateformes, actualisé chaque jour)
                            let top10Movies = appState.top10FranceMovies.filter { !appState.isDisliked($0) }.prefix(10)
                            if !top10Movies.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    top10RowHeader(title: appState.activeProfileIsKidsMode ? "Top 10 des films Jeunesse en France" : "Top 10 des films en France aujourd'hui")

                                    ScrollViewReader { rowProxy in
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            LazyHStack(alignment: .top, spacing: rowSpacing + 6) {
                                                ForEach(Array(top10Movies.enumerated()), id: \.element.uniqueKey) { idx, item in
                                                    let cardId = "top10_m::\(item.uniqueKey)"
                                                    NavigationLink(destination: DetailView(preview: item)) {
                                                        Top10RankCardView(rank: idx + 1, item: item)
                                                    }
                                                    .id(cardId)
                                                    #if os(tvOS)
                                                    .focused($focusedHomeCardId, equals: cardId)
                                                    .buttonStyle(PinceflixFocusCardButtonStyle(cornerRadius: 10))
                                                    #else
                                                    .buttonStyle(.plain)
                                                    #endif
                                                    .simultaneousGesture(TapGesture().onEnded {
                                                        appState.rememberHomeCard(rowId: "home_row_top10_m", cardId: cardId)
                                                    })
                                                }
                                            }
                                            .padding(.horizontal)
                                        }
                                        .onChange(of: appState.restoreHomeCardNonce) { _, _ in
                                            if appState.lastOpenedHomeRowId == "home_row_top10_m", let cid = appState.lastOpenedHomeCardId {
                                                rowProxy.scrollTo(cid, anchor: .center)
                                            }
                                        }
                                    }
                                }
                                .id("home_row_top10_m")
                            }

                            // Top 10 des séries en France aujourd'hui (toutes plateformes, actualisé chaque jour)
                            let top10Series = appState.top10FranceSeries.filter { !appState.isDisliked($0) }.prefix(10)
                            if !top10Series.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    top10RowHeader(title: appState.activeProfileIsKidsMode ? "Top 10 des séries Jeunesse en France" : "Top 10 des séries en France aujourd'hui")

                                    ScrollViewReader { rowProxy in
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            LazyHStack(alignment: .top, spacing: rowSpacing + 6) {
                                                ForEach(Array(top10Series.enumerated()), id: \.element.uniqueKey) { idx, item in
                                                    let cardId = "top10_s::\(item.uniqueKey)"
                                                    NavigationLink(destination: DetailView(preview: item)) {
                                                        Top10RankCardView(rank: idx + 1, item: item)
                                                    }
                                                    .id(cardId)
                                                    #if os(tvOS)
                                                    .focused($focusedHomeCardId, equals: cardId)
                                                    .buttonStyle(PinceflixFocusCardButtonStyle(cornerRadius: 10))
                                                    #else
                                                    .buttonStyle(.plain)
                                                    #endif
                                                    .simultaneousGesture(TapGesture().onEnded {
                                                        appState.rememberHomeCard(rowId: "home_row_top10_s", cardId: cardId)
                                                    })
                                                }
                                            }
                                            .padding(.horizontal)
                                        }
                                        .onChange(of: appState.restoreHomeCardNonce) { _, _ in
                                            if appState.lastOpenedHomeRowId == "home_row_top10_s", let cid = appState.lastOpenedHomeCardId {
                                                rowProxy.scrollTo(cid, anchor: .center)
                                            }
                                        }
                                    }
                                }
                                .id("home_row_top10_s")
                            }

                            // Lignes personnalisées « Films pour vous » et « Séries pour vous » (basées sur vos visionnages, J'aime et Ma liste)
                            if !appState.recommendedMoviesForYou.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 8) {
                                        Text("Films pour vous")
                                            .font(.headline)
                                            .foregroundStyle(.white)
                                        Image(systemName: "sparkles")
                                            .font(.caption.bold())
                                            .foregroundStyle(Color(red: 0.90, green: 0.04, blue: 0.08))
                                    }
                                    .padding(.horizontal)

                                    ScrollViewReader { rowProxy in
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            LazyHStack(alignment: .top, spacing: rowSpacing) {
                                                ForEach(appState.recommendedMoviesForYou, id: \.uniqueKey) { item in
                                                    let cardId = "rec_m::\(item.uniqueKey)"
                                                    NavigationLink(destination: DetailView(preview: item)) {
                                                        PosterCardView(item: item)
                                                    }
                                                    .id(cardId)
                                                    #if os(tvOS)
                                                    .focused($focusedHomeCardId, equals: cardId)
                                                    .buttonStyle(PinceflixFocusCardButtonStyle(cornerRadius: 10))
                                                    #else
                                                    .buttonStyle(.plain)
                                                    #endif
                                                    .simultaneousGesture(TapGesture().onEnded {
                                                        appState.rememberHomeCard(rowId: "home_row_rec_m", cardId: cardId)
                                                    })
                                                }
                                            }
                                            .padding(.horizontal)
                                        }
                                        .onChange(of: appState.restoreHomeCardNonce) { _, _ in
                                            if appState.lastOpenedHomeRowId == "home_row_rec_m", let cid = appState.lastOpenedHomeCardId {
                                                rowProxy.scrollTo(cid, anchor: .center)
                                            }
                                        }
                                    }
                                }
                                .id("home_row_rec_m")
                            }

                            if !appState.recommendedSeriesForYou.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 8) {
                                        Text("Séries pour vous")
                                            .font(.headline)
                                            .foregroundStyle(.white)
                                        Image(systemName: "sparkles")
                                            .font(.caption.bold())
                                            .foregroundStyle(Color(red: 0.90, green: 0.04, blue: 0.08))
                                    }
                                    .padding(.horizontal)

                                    ScrollViewReader { rowProxy in
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            LazyHStack(alignment: .top, spacing: rowSpacing) {
                                                ForEach(appState.recommendedSeriesForYou, id: \.uniqueKey) { item in
                                                    let cardId = "rec_s::\(item.uniqueKey)"
                                                    NavigationLink(destination: DetailView(preview: item)) {
                                                        PosterCardView(item: item)
                                                    }
                                                    .id(cardId)
                                                    #if os(tvOS)
                                                    .focused($focusedHomeCardId, equals: cardId)
                                                    .buttonStyle(PinceflixFocusCardButtonStyle(cornerRadius: 10))
                                                    #else
                                                    .buttonStyle(.plain)
                                                    #endif
                                                    .simultaneousGesture(TapGesture().onEnded {
                                                        appState.rememberHomeCard(rowId: "home_row_rec_s", cardId: cardId)
                                                    })
                                                }
                                            }
                                            .padding(.horizontal)
                                        }
                                        .onChange(of: appState.restoreHomeCardNonce) { _, _ in
                                            if appState.lastOpenedHomeRowId == "home_row_rec_s", let cid = appState.lastOpenedHomeCardId {
                                                rowProxy.scrollTo(cid, anchor: .center)
                                            }
                                        }
                                    }
                                }
                                .id("home_row_rec_s")
                            }

                            // Ligne « Parce que vous avez regardé [Dernier titre] »
                            if !appState.becauseYouWatchedItems.isEmpty, let bwTitle = appState.becauseYouWatchedTitle, !bwTitle.isEmpty {
                                becauseYouWatchedHomeSection(title: bwTitle)
                                    .id("home_row_bw")
                            }

                            // Catalogues (les titres dislikés sont masqués des suggestions)
                            ForEach(appState.homeRows) { row in
                                let visibleItems = row.items.filter { !appState.isDisliked($0) }
                                if !visibleItems.isEmpty {
                                    let rowAnchorId = "home_row_\(row.id)"
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text(row.title)
                                            .font(.headline)
                                            .foregroundStyle(.white)
                                            .padding(.horizontal)

                                        ScrollViewReader { rowProxy in
                                            ScrollView(.horizontal, showsIndicators: false) {
                                                LazyHStack(alignment: .top, spacing: rowSpacing) {
                                                    ForEach(visibleItems, id: \.uniqueKey) { item in
                                                        let cardId = "row_\(row.id)::\(item.uniqueKey)"
                                                        NavigationLink(destination: DetailView(preview: item)) {
                                                            PosterCardView(item: item)
                                                        }
                                                        .id(cardId)
                                                        #if os(tvOS)
                                                        .focused($focusedHomeCardId, equals: cardId)
                                                        .buttonStyle(PinceflixFocusCardButtonStyle(cornerRadius: 10))
                                                        #else
                                                        .buttonStyle(.plain)
                                                        #endif
                                                        .simultaneousGesture(TapGesture().onEnded {
                                                            appState.rememberHomeCard(rowId: rowAnchorId, cardId: cardId)
                                                        })
                                                    }
                                                    let moreCardId = "more_\(row.id)"
                                                    NavigationLink(destination: CollectionView(row: row)) {
                                                        seeAllCollectionCard(row: row)
                                                    }
                                                    .id(moreCardId)
                                                    #if os(tvOS)
                                                    .focused($focusedHomeCardId, equals: moreCardId)
                                                    .buttonStyle(PinceflixFocusCardButtonStyle(cornerRadius: 10))
                                                    #else
                                                    .buttonStyle(.plain)
                                                    #endif
                                                    .simultaneousGesture(TapGesture().onEnded {
                                                        appState.rememberHomeCard(rowId: rowAnchorId, cardId: moreCardId)
                                                    })
                                                }
                                                .padding(.horizontal)
                                            }
                                            #if os(tvOS)
                                            .focusSection()
                                            #endif
                                            .onChange(of: appState.restoreHomeCardNonce) { _, _ in
                                                if appState.lastOpenedHomeRowId == rowAnchorId, let cid = appState.lastOpenedHomeCardId {
                                                    rowProxy.scrollTo(cid, anchor: .center)
                                                }
                                            }
                                        }
                                    }
                                    .id(rowAnchorId)
                                }
                            }
                            } // LazyVStack
                            } // VStack
                            .padding(.vertical)
                        } // ScrollView
                    #if os(iOS)
                    .refreshable {
                        await appState.refreshHome()
                    }
                    #endif
                    #if os(tvOS)
                    .onChange(of: focusedHomeCardId) { _, newId in
                        guard let newId else { return }
                        if newId.hasPrefix("cw::") {
                            appState.rememberHomeCard(rowId: "home_row_cw", cardId: newId)
                        } else if newId.hasPrefix("top10_m::") {
                            appState.rememberHomeCard(rowId: "home_row_top10_m", cardId: newId)
                        } else if newId.hasPrefix("top10_s::") {
                            appState.rememberHomeCard(rowId: "home_row_top10_s", cardId: newId)
                        } else if newId.hasPrefix("rec_m::") {
                            appState.rememberHomeCard(rowId: "home_row_rec_m", cardId: newId)
                        } else if newId.hasPrefix("rec_s::") {
                            appState.rememberHomeCard(rowId: "home_row_rec_s", cardId: newId)
                        } else if newId.hasPrefix("bw::") {
                            appState.rememberHomeCard(rowId: "home_row_bw", cardId: newId)
                        } else if newId.hasPrefix("row_"), let sep = newId.range(of: "::") {
                            let rId = String(newId[newId.index(newId.startIndex, offsetBy: 4)..<sep.lowerBound])
                            appState.rememberHomeCard(rowId: "home_row_\(rId)", cardId: newId)
                        } else if newId.hasPrefix("more_") {
                            let rId = String(newId.dropFirst(5))
                            appState.rememberHomeCard(rowId: "home_row_\(rId)", cardId: newId)
                        }
                    }
                    .onChange(of: heroFocusTarget) { _, target in
                        if let target, !appState.isRestoringHomeCard {
                            let anchorId = (target == "update" || target == "update_later") ? "home_top_anchor" : "home_hero_anchor"
                            withAnimation(.easeOut(duration: 0.22)) {
                                scrollProxy.scrollTo(anchorId, anchor: .top)
                            }
                        }
                    }
                    .onChange(of: heroIndex) { _, _ in
                        if (heroFocusTarget == "play" || heroFocusTarget == "fav") && !appState.isRestoringHomeCard {
                            scrollProxy.scrollTo("home_hero_anchor", anchor: .top)
                        }
                    }
                    #endif
                    .onAppear {
                        if didAppearHomeOnce, let rowId = appState.lastOpenedHomeRowId, let cardId = appState.lastOpenedHomeCardId {
                            appState.isRestoringHomeCard = true
                            scrollProxy.scrollTo(rowId, anchor: .center)
                            appState.restoreHomeCardNonce &+= 1
                            #if os(tvOS)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                focusedHomeCardId = cardId
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                                if focusedHomeCardId != cardId {
                                    focusedHomeCardId = cardId
                                }
                                appState.isRestoringHomeCard = false
                            }
                            #else
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                                appState.isRestoringHomeCard = false
                            }
                            #endif
                        }
                        didAppearHomeOnce = true
                    }
                    .onChange(of: appState.restoreHomeCardNonce) { _, _ in
                        guard let rowId = appState.lastOpenedHomeRowId, let cardId = appState.lastOpenedHomeCardId else { return }
                        appState.isRestoringHomeCard = true
                        scrollProxy.scrollTo(rowId, anchor: .center)
                        #if os(tvOS)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                            focusedHomeCardId = cardId
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
                            if focusedHomeCardId != cardId {
                                focusedHomeCardId = cardId
                            }
                            appState.isRestoringHomeCard = false
                        }
                        #else
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                            appState.isRestoringHomeCard = false
                        }
                        #endif
                    }
                    .onChange(of: appState.homeScrollToTopNonce) { _, _ in
                        appState.clearRememberedHomeCard()
                        withAnimation(.easeOut(duration: 0.28)) {
                            scrollProxy.scrollTo("home_top_anchor", anchor: .top)
                        }
                    }
                    .onChange(of: appState.returnToHomeTrigger) { _, _ in
                        if let rowId = appState.lastOpenedHomeRowId, let cardId = appState.lastOpenedHomeCardId {
                            appState.isRestoringHomeCard = true
                            scrollProxy.scrollTo(rowId, anchor: .center)
                            appState.restoreHomeCardNonce &+= 1
                            #if os(tvOS)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                                focusedHomeCardId = cardId
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                                appState.isRestoringHomeCard = false
                            }
                            #else
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                                appState.isRestoringHomeCard = false
                            }
                            #endif
                        } else {
                            withAnimation(.easeOut(duration: 0.28)) {
                                scrollProxy.scrollTo("home_top_anchor", anchor: .top)
                            }
                        }
                    }
                    } // ScrollViewReader
                    } // else
                } // VStack(spacing: 0)
            } // ZStack
            .onChange(of: appState.activeProfileId) { _, _ in
                heroIndex = 0
                didAppearHomeOnce = false
                appState.clearRememberedHomeCard()
            }
            .task {
                if appState.homeRows.isEmpty && appState.activeProfile != nil {
                    await appState.refreshHome()
                }
            }
            .task(id: "\(appState.heroSlides.count)_\(heroManualResetNonce)") {
                let count = appState.heroSlides.count
                guard count > 1 else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 6_500_000_000)
                    guard !Task.isCancelled, appState.heroSlides.count > 1 else { break }
                    if !appState.showProfilePicker && !appState.showIntroNow {
                        #if os(tvOS)
                        // Ne fait pas défiler le Hero en arrière-plan quand l'utilisateur navigue dans les rangées (zéro micro-saccade !)
                        guard focusedHomeCardId == nil else { continue }
                        #endif
                        withAnimation(.easeInOut(duration: 0.45)) {
                            heroIndex = (heroIndex + 1) % appState.heroSlides.count
                        }
                    }
                }
            }
            .alert("Mise à jour Pinceflix v\(appState.availableUpdateVersion ?? "")", isPresented: $showTvUpdateInfo) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("La nouvelle version v\(appState.availableUpdateVersion ?? "") est disponible.\n\n\(appState.availableUpdateNotes)\n\nInstallez la mise à jour depuis SideStore / AltStore ou GitHub Releases (Pinceflix-tvOS.ipa).")
            }
    }

    @ViewBuilder
    private var continueWatchingRowSection: some View {
        let items = appState.continueWatchingItems
        VStack(alignment: .leading, spacing: 10) {
            Text("Reprendre la lecture")
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal)

            ScrollViewReader { rowProxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: rowSpacing) {
                        ForEach(Array(items.enumerated()), id: \.element.item.uniqueKey) { idx, entry in
                            let cardId = "cw::\(entry.item.uniqueKey)"
                            NavigationLink(destination: DetailView(preview: entry.item, autoResumeEpisodeId: entry.episodeId)) {
                                PosterCardView(
                                    item: entry.item,
                                    progress: entry.progressFraction,
                                    subtitleNote: entry.episodeTitle,
                                    onRemoveFromContinueWatching: {
                                        handleRemoveFromContinueWatching(entry, at: idx)
                                    }
                                )
                            }
                            .id(cardId)
                            #if os(tvOS)
                            .focused($focusedHomeCardId, equals: cardId)
                            .buttonStyle(PinceflixFocusCardButtonStyle(cornerRadius: 10))
                            #else
                            .buttonStyle(.plain)
                            #endif
                            .simultaneousGesture(TapGesture().onEnded {
                                appState.rememberHomeCard(rowId: "home_row_cw", cardId: cardId)
                            })
                        }
                    }
                    .padding(.horizontal)
                }
                .onChange(of: appState.restoreHomeCardNonce) { _, _ in
                    if appState.lastOpenedHomeRowId == "home_row_cw", let cid = appState.lastOpenedHomeCardId {
                        rowProxy.scrollTo(cid, anchor: .center)
                    }
                }
            }
        }
    }

    private func handleRemoveFromContinueWatching(_ entry: WatchProgress, at idx: Int) {
        let remaining = appState.continueWatchingItems.filter {
            AppState.canonicalBaseId($0.item.id) != AppState.canonicalBaseId(entry.item.id)
        }
        appState.removeFromWatchHistory(entry.item)
        #if os(tvOS)
        let targetCardId = nextFocusCardIdAfterContinueRemoval(remaining: remaining, removedIndex: idx)
        if let targetCardId {
            if targetCardId.hasPrefix("cw::") {
                appState.rememberHomeCard(rowId: "home_row_cw", cardId: targetCardId)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                focusedHomeCardId = targetCardId
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                if focusedHomeCardId != targetCardId {
                    focusedHomeCardId = targetCardId
                }
            }
        }
        #endif
    }

    #if os(tvOS)
    private func nextFocusCardIdAfterContinueRemoval(remaining: [WatchProgress], removedIndex: Int) -> String? {
        if !remaining.isEmpty {
            let keepIdx = min(removedIndex, remaining.count - 1)
            return "cw::\(remaining[keepIdx].item.uniqueKey)"
        }
        if let first = appState.top10FranceMovies.first(where: { !appState.isDisliked($0) }) {
            return "top10_m::\(first.uniqueKey)"
        }
        if let first = appState.top10FranceSeries.first(where: { !appState.isDisliked($0) }) {
            return "top10_s::\(first.uniqueKey)"
        }
        if let first = appState.recommendedMoviesForYou.first {
            return "rec_m::\(first.uniqueKey)"
        }
        if let first = appState.recommendedSeriesForYou.first {
            return "rec_s::\(first.uniqueKey)"
        }
        for row in appState.homeRows {
            if let first = row.items.first(where: { !appState.isDisliked($0) }) {
                return "row_\(row.id)::\(first.uniqueKey)"
            }
        }
        return nil
    }
    #endif

    @ViewBuilder
    private func becauseYouWatchedHomeSection(title: String) -> some View {
        let items = appState.becauseYouWatchedItems.filter { !appState.isDisliked($0) }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.caption.bold())
                        .foregroundStyle(Color(red: 0.90, green: 0.04, blue: 0.08))
                    Text("Parce que vous avez regardé « \(title) »")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal)

                ScrollViewReader { rowProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: rowSpacing) {
                            ForEach(items, id: \.uniqueKey) { item in
                                let cardId = "bw::\(item.uniqueKey)"
                                NavigationLink(destination: DetailView(preview: item)) {
                                    PosterCardView(item: item)
                                }
                                .id(cardId)
                                #if os(tvOS)
                                .focused($focusedHomeCardId, equals: cardId)
                                .buttonStyle(PinceflixFocusCardButtonStyle(cornerRadius: 10))
                                #else
                                .buttonStyle(.plain)
                                #endif
                                .simultaneousGesture(TapGesture().onEnded {
                                    appState.rememberHomeCard(rowId: "home_row_bw", cardId: cardId)
                                })
                            }
                        }
                        .padding(.horizontal)
                    }
                    #if os(tvOS)
                    .focusSection()
                    #endif
                    .onChange(of: appState.restoreHomeCardNonce) { _, _ in
                        if appState.lastOpenedHomeRowId == "home_row_bw", let cid = appState.lastOpenedHomeCardId {
                            rowProxy.scrollTo(cid, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func top10RowHeader(title: String) -> some View {
        HStack(spacing: 10) {
            Text("TOP 10")
                .font(.caption2.weight(.black))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color(red: 0.90, green: 0.04, blue: 0.08))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(title)
                .font(.headline.weight(.black))
                .foregroundStyle(.white)
                .lineLimit(1)
            #if os(tvOS)
            Text("• Toutes plateformes • Mis à jour aujourd'hui")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
            #endif
        }
        .padding(.horizontal)
    }

    @ViewBuilder
    private func homeUpdateBanner(version: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title2.bold())
                    .foregroundStyle(Color(red: 0.90, green: 0.04, blue: 0.08))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Mise à jour Pinceflix v\(version) disponible")
                        .font(.headline.bold())
                        .foregroundStyle(.white)
                    if !appState.availableUpdateNotes.isEmpty {
                        Text(appState.availableUpdateNotes)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 12) {
                Button {
                    #if os(tvOS)
                    showTvUpdateInfo = true
                    #else
                    if let url = appState.availableUpdateURL ?? URL(string: "https://github.com/b8df8ty7fw-art/Pinceflix/releases/latest") {
                        openURL(url)
                    }
                    #endif
                } label: {
                    Label("Mettre à jour maintenant", systemImage: "arrow.down.circle.fill")
                        .font(.subheadline.bold())
                }
                #if os(tvOS)
                .focused($heroFocusTarget, equals: "update")
                .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: true))
                #else
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.90, green: 0.04, blue: 0.08))
                #endif

                Button {
                    withAnimation {
                        appState.updateDismissedForSession = true
                    }
                } label: {
                    Text("Plus tard")
                        .font(.subheadline.weight(.semibold))
                }
                #if os(tvOS)
                .focused($heroFocusTarget, equals: "update_later")
                .buttonStyle(PinceflixFocusPillButtonStyle())
                #else
                .buttonStyle(.bordered)
                .tint(.white.opacity(0.85))
                #endif
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(red: 0.16, green: 0.06, blue: 0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color(red: 0.90, green: 0.04, blue: 0.08).opacity(0.75), lineWidth: 1.5)
                )
        )
    }

    @ViewBuilder
    private func heroCarouselSection() -> some View {
        let slides = appState.heroSlides
        let safeIdx = slides.isEmpty ? 0 : (heroIndex % slides.count)

        VStack(spacing: 10) {
            #if os(iOS)
            TabView(selection: $heroIndex) {
                ForEach(Array(slides.enumerated()), id: \.element.id) { idx, slide in
                    heroBanner(slide.item, badge: slide.badge)
                        .tag(idx)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: heroHeight)
            #else
            if slides.indices.contains(safeIdx) {
                // Ne pas mettre `.id(slides[safeIdx].id)` sur le conteneur des boutons tvOS :
                // les boutons Lecture et Ma liste conservent ainsi 100 % du focus en zappant Gauche/Droite !
                ZStack {
                    heroBanner(slides[safeIdx].item, badge: slides[safeIdx].badge)
                }
                .frame(height: heroHeight)
                .clipped()
            }
            #endif

            if slides.count > 1 {
                HStack(spacing: 8) {
                    #if os(tvOS)
                    Button {
                        withAnimation(.easeInOut(duration: 0.45)) {
                            heroIndex = (safeIdx - 1 + slides.count) % slides.count
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.callout.bold())
                    }
                    .focused($heroFocusTarget, equals: "prev")
                    .buttonStyle(PinceflixFocusPillButtonStyle(horizontalPadding: 14, verticalPadding: 10))
                    #endif

                    ForEach(0..<slides.count, id: \.self) { idx in
                        Capsule()
                            .fill(idx == safeIdx ? Color(red: 0.90, green: 0.04, blue: 0.08) : Color.white.opacity(0.28))
                            .frame(width: idx == safeIdx ? 22 : 7, height: 7)
                            .animation(.easeInOut(duration: 0.25), value: safeIdx)
                            #if os(iOS)
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.45)) { heroIndex = idx }
                            }
                            #endif
                    }

                    #if os(tvOS)
                    Button {
                        withAnimation(.easeInOut(duration: 0.45)) {
                            heroIndex = (safeIdx + 1) % slides.count
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.callout.bold())
                    }
                    .focused($heroFocusTarget, equals: "next")
                    .buttonStyle(PinceflixFocusPillButtonStyle(horizontalPadding: 14, verticalPadding: 10))
                    #endif
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func heroBanner(_ item: MetaPreview, badge: String?) -> some View {
        let isCompactPhone: Bool = {
            #if os(tvOS)
            return false
            #else
            return hSizeClass != .regular
            #endif
        }()
        let isTV: Bool = {
            #if os(tvOS)
            return true
            #else
            return false
            #endif
        }()
        let heroImgURL = isCompactPhone ? (item.poster ?? item.background ?? "") : (item.background ?? item.poster ?? "")

        ZStack(alignment: isCompactPhone ? .bottom : .bottomLeading) {
            CachedAsyncImage(urlString: heroImgURL) {
                Rectangle().fill(Color.white.opacity(0.08))
            }
            .frame(maxWidth: .infinity, minHeight: heroHeight, maxHeight: heroHeight, alignment: .top)
            .clipped()
            .overlay(
                ZStack {
                    LinearGradient(
                        colors: [.clear, Color.black.opacity(0.28), Color(red: 0.05, green: 0.05, blue: 0.07).opacity(0.98)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    if !isCompactPhone {
                        // Vignette latérale gauche façon Netflix Grand Écran (iPad & Apple TV)
                        LinearGradient(
                            colors: [Color(red: 0.05, green: 0.05, blue: 0.07).opacity(0.88), Color.black.opacity(0.35), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    }
                }
            )

            VStack(alignment: isCompactPhone ? .center : .leading, spacing: isTV ? 14 : 10) {
                if let badge, !badge.isEmpty {
                    Text(badge.uppercased())
                        .font(isTV ? .caption.bold() : .caption2.bold())
                        .tracking(0.6)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color(red: 0.90, green: 0.04, blue: 0.08).opacity(0.92))
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }

                if !isCompactPhone {
                    HStack(spacing: 10) {
                        if let rating = item.imdbRating, !rating.isEmpty {
                            Text("★ \(rating)")
                                .font(isTV ? .headline.bold() : .caption.bold())
                                .foregroundStyle(.green)
                        }
                        if let year = item.releaseInfo, !year.isEmpty {
                            Text(year)
                                .font(isTV ? .headline : .caption)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        if let genres = item.genres, !genres.isEmpty {
                            Text(StremioClient.translateGenres(genres)?.prefix(3).joined(separator: " • ") ?? "")
                                .font(isTV ? .headline : .caption)
                                .foregroundStyle(.white.opacity(0.82))
                        }
                    }
                }

                OfficialTitleLogoView(
                    item: item,
                    maxHeight: isTV ? 120 : (isCompactPhone ? 68 : 88),
                    maxWidth: isTV ? 540 : (isCompactPhone ? 280 : 420),
                    fallbackFont: heroTitleFont,
                    alignment: isCompactPhone ? .center : .leading
                )
                .frame(maxWidth: isTV ? 820 : (isCompactPhone ? .infinity : 540), alignment: isCompactPhone ? .center : .leading)

                if isCompactPhone {
                    if let genres = item.genres, !genres.isEmpty {
                        Text(StremioClient.translateGenres(genres)?.prefix(3).joined(separator: " • ") ?? "")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.88))
                    }
                } else if let desc = item.description, !desc.isEmpty {
                    Text(desc)
                        .font(isTV ? .callout : .subheadline)
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(isTV ? 3 : 2)
                        .frame(maxWidth: isTV ? 760 : 520, alignment: .leading)
                }

                HStack(spacing: isTV ? 18 : 12) {
                    NavigationLink(destination: DetailView(preview: item)) {
                        Label(item.type == "movie" ? "Lecture" : "Épisodes", systemImage: "play.fill")
                            .font(isTV ? .headline.bold() : .subheadline.bold())
                            .frame(maxWidth: isCompactPhone ? .infinity : nil)
                    }
                    #if os(tvOS)
                    .focused($heroFocusTarget, equals: "play")
                    .onMoveCommand { dir in
                        let count = appState.heroSlides.count
                        if dir == .left && count > 1 {
                            withAnimation(.easeInOut(duration: 0.30)) {
                                heroIndex = (heroIndex - 1 + count) % count
                            }
                            heroManualResetNonce &+= 1
                            heroFocusTarget = "play"
                        }
                    }
                    #endif
                    .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: true, cornerRadius: 10, horizontalPadding: isTV ? 34 : 22, verticalPadding: isTV ? 16 : 12))

                    Button {
                        appState.toggleFavorite(item)
                    } label: {
                        Label("Ma liste", systemImage: appState.isFavorite(item) ? "checkmark" : "plus")
                            .font(isTV ? .headline.bold() : .subheadline.bold())
                            .frame(maxWidth: isCompactPhone ? .infinity : nil)
                    }
                    #if os(tvOS)
                    .focused($heroFocusTarget, equals: "fav")
                    .onMoveCommand { dir in
                        let count = appState.heroSlides.count
                        if dir == .right && count > 1 {
                            withAnimation(.easeInOut(duration: 0.30)) {
                                heroIndex = (heroIndex + 1) % count
                            }
                            heroManualResetNonce &+= 1
                            heroFocusTarget = "fav"
                        }
                    }
                    #endif
                    .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: appState.isFavorite(item), unfocusedBackground: Color.white.opacity(0.22), cornerRadius: 10, horizontalPadding: isTV ? 28 : 20, verticalPadding: isTV ? 16 : 12))
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: isCompactPhone ? .center : .leading)
            .padding(isTV ? 42 : (isCompactPhone ? 18 : 28))
        }
        .clipShape(RoundedRectangle(cornerRadius: isTV ? 20 : 16))
        .overlay(
            RoundedRectangle(cornerRadius: isTV ? 20 : 16)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    private var heroHeight: CGFloat {
        #if os(tvOS)
        return 760
        #else
        return hSizeClass == .regular ? 440 : 420
        #endif
    }

    private var heroTitleFont: Font {
        #if os(tvOS)
        return .system(size: 52, weight: .black)
        #else
        return hSizeClass == .regular ? .system(size: 36, weight: .black) : .title2.bold()
        #endif
    }

    private var avatarHeaderSize: CGFloat {
        #if os(tvOS)
        return 48
        #else
        return 34
        #endif
    }

    @ViewBuilder
    private func seeAllCollectionCard(row: HomeRow) -> some View {
        let w: CGFloat = {
            #if os(tvOS)
            return appState.posterCardSize.tvWidth
            #else
            return hSizeClass == .regular ? appState.posterCardSize.ipadWidth : appState.posterCardSize.iphoneWidth
            #endif
        }()
        let h = w * 1.5
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.14, green: 0.14, blue: 0.20), Color(red: 0.08, green: 0.08, blue: 0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.white.opacity(0.16), lineWidth: 1)
                    )
                VStack(spacing: 10) {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.title2.bold())
                        .foregroundStyle(Color(red: 0.90, green: 0.04, blue: 0.08))
                    Text("Voir toute la\ncollection")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(8)
            }
            .frame(width: w, height: h)

            Text("Collection complète")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                .frame(width: w, alignment: .leading)
        }
        .accessibilityLabel("Voir toute la collection \(row.title)")
    }

    private var rowSpacing: CGFloat {
        #if os(tvOS)
        return 32
        #else
        return 14
        #endif
    }
}
