import SwiftUI

#if os(tvOS)
private struct TvFreeboxCardButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isFocused ? Color.white : Color(red: 0.09, green: 0.09, blue: 0.14))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(isFocused ? Color.white : Color.white.opacity(0.14), lineWidth: isFocused ? 4 : 1)
            )
            .foregroundStyle(isFocused ? Color.black : Color.white)
            .scaleEffect(configuration.isPressed ? 0.97 : (isFocused ? 1.05 : 1.0))
            .shadow(color: isFocused ? .white.opacity(0.45) : .black.opacity(0.35), radius: isFocused ? 14 : 6, y: 4)
            .animation(.easeOut(duration: 0.14), value: isFocused)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
    }
}
#endif

private func tvClockString() -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "fr_FR")
    f.dateFormat = "EEE dd MMM • HH:mm"
    return f.string(from: Date())
}

struct TvFreeboxChannelCard: View {
    let channel: TvChannelItem
    let displayNumber: Int
    let logoUrl: String?
    let epg: TvChannelEpg?
    let isFavorite: Bool
    let onTap: () -> Void
    let onToggleFavorite: () -> Void

    private var initials: String {
        let parts = channel.name
            .replacingOccurrences(of: "[^A-Za-z0-9+]", with: " ", options: .regularExpression)
            .split(separator: " ")
            .prefix(2)
            .map { String($0.prefix(3)) }
        let joined = parts.joined(separator: " ").uppercased()
        return joined.isEmpty ? "TV" : joined
    }

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 8) {
            // Grand encadré logo plein cadre (format Box TV haute lisibilité)
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(red: 0.14, green: 0.15, blue: 0.22))

                if let logoStr = logoUrl, let url = URL(string: logoStr) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let img):
                            img.resizable()
                                .scaledToFit()
                                .padding(6)
                        default:
                            Text(initials)
                                .font(.title2.weight(.black))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text(initials)
                        .font(.title2.weight(.black))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }

                // Superpositions discrètes (numéro à gauche, DIRECT + étoile à droite, barre EPG en bas)
                VStack {
                    HStack(spacing: 6) {
                        Text("\(displayNumber)")
                            .font(.caption.weight(.black))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.72))
                            .clipShape(RoundedRectangle(cornerRadius: 6))

                        Spacer()

                        Text("DIRECT")
                            .font(.system(size: 9, weight: .black))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(red: 0.90, green: 0.04, blue: 0.08))
                            .clipShape(Capsule())

                        if isFavorite {
                            Image(systemName: "star.fill")
                                .font(.caption2.bold())
                                .foregroundStyle(.yellow)
                                .padding(4)
                                .background(Color.black.opacity(0.72))
                                .clipShape(Circle())
                        }
                    }
                    .padding(6)

                    Spacer()

                    if let cur = epg?.current {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.black.opacity(0.45))
                                Rectangle()
                                    .fill(Color(red: 0.90, green: 0.04, blue: 0.08))
                                    .frame(width: geo.size.width * cur.progressFraction())
                            }
                        }
                        .frame(height: 3.5)
                    }
                }
            }
            #if os(tvOS)
            .frame(height: 126)
            #else
            .frame(height: 94)
            #endif
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(channel.name)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                Text(epg?.current?.title ?? (channel.category.isEmpty ? "TV en direct" : channel.category))
                    .font(.caption2)
                    .opacity(0.74)
                    .lineLimit(1)
            }
        }
        .padding(10)

        #if os(tvOS)
        Button(action: onTap) {
            content
        }
        .buttonStyle(TvFreeboxCardButtonStyle())
        .contextMenu {
            Button {
                onTap()
            } label: {
                Label("Regarder en direct", systemImage: "play.fill")
            }
            Button {
                onToggleFavorite()
            } label: {
                Label(
                    isFavorite ? "Retirer des Favoris TV" : "Ajouter aux Favoris TV",
                    systemImage: isFavorite ? "star.slash.fill" : "star.fill"
                )
            }
        }
        #else
        ZStack(alignment: .topTrailing) {
            Button(action: onTap) {
                content
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(red: 0.09, green: 0.09, blue: 0.14))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 1)
                    )
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    onTap()
                } label: {
                    Label("Regarder en direct", systemImage: "play.fill")
                }
                Button {
                    onToggleFavorite()
                } label: {
                    Label(
                        isFavorite ? "Retirer des Favoris TV" : "Ajouter aux Favoris TV",
                        systemImage: isFavorite ? "star.slash.fill" : "star.fill"
                    )
                }
            }

            if !isFavorite {
                Button(action: onToggleFavorite) {
                    Image(systemName: "star")
                        .font(.caption2.bold())
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(6)
                        .background(Color.black.opacity(0.55))
                        .clipShape(Circle())
                }
                .padding(.top, 14)
                .padding(.trailing, 14)
                .accessibilityLabel("Ajouter aux favoris TV")
            }
        }
        #endif
    }
}

struct TvFreeboxHomeView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.openURL) private var openURL
    @State private var clockLabel: String = tvClockString()
    @State private var showTvUpdateInfo = false

    private var columns: [GridItem] {
        #if os(tvOS)
        return [GridItem(.adaptive(minimum: 270), spacing: 22)]
        #else
        return [GridItem(.adaptive(minimum: 164), spacing: 14)]
        #endif
    }

    private var isSportSelected: Bool {
        appState.tvSelectedCategory == TvCatalogOrganizer.catSport
    }

    private var frenchChannels: [TvChannelItem] {
        let fr = appState.tvChannels.filter { TvCatalogOrganizer.isFrenchHomeChannel($0) }
        return fr.isEmpty ? appState.tvChannels : fr
    }

    private var visibleChannels: [TvChannelItem] {
        switch appState.tvSelectedCategory {
        case "__favs__":
            return appState.tvFavorites
        case "__all__":
            return frenchChannels
        case TvCatalogOrganizer.catSport:
            let allSport = frenchChannels.filter {
                $0.category == TvCatalogOrganizer.catSport || $0.genres.contains(TvCatalogOrganizer.catSport)
            }
            if appState.tvSelectedSportDiscipline == TvCatalogOrganizer.sportAll { return allSport }
            return allSport.filter { $0.genres.contains(appState.tvSelectedSportDiscipline) }
        default:
            return appState.tvChannels.filter {
                $0.category == appState.tvSelectedCategory || $0.genres.contains(appState.tvSelectedCategory)
            }
        }
    }

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()

            if appState.isLoadingTvHome && appState.tvChannels.isEmpty {
                VStack(spacing: 14) {
                    ProgressView().tint(.red)
                    Text("Chargement des chaînes TV en direct...")
                        .foregroundStyle(.secondary)
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            Color.clear.frame(height: 1).id("tv_home_top")
                            if let newVer = appState.availableUpdateVersion, !appState.updateDismissedForSession {
                                updateBanner(version: newVer)
                            }

                            headerCard

                            categoryBar

                            if appState.tvSportDisciplines.count > 1 && (isSportSelected || appState.tvSelectedCategory == "__all__") {
                                sportDisciplineBar
                            }

                            if visibleChannels.isEmpty {
                                Text(
                                    appState.tvSelectedCategory == "__favs__"
                                    ? "Aucune chaîne favorite. Maintenez OK sur une chaîne pour l'épingler ici."
                                    : "Aucune chaîne trouvée dans cette catégorie pour ce profil TV."
                                )
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 24)
                            } else {
                                LazyVGrid(columns: columns, spacing: 18) {
                                    ForEach(Array(visibleChannels.enumerated()), id: \.element.uniqueKey) { idx, ch in
                                        TvFreeboxChannelCard(
                                            channel: ch,
                                            displayNumber: ch.channelNumber > 0 ? ch.channelNumber : (idx + 1),
                                            logoUrl: appState.bestLogoForChannel(ch),
                                            epg: appState.epgForChannel(ch),
                                            isFavorite: appState.isTvFavorite(ch),
                                            onTap: { appState.openTvChannel(ch) },
                                            onToggleFavorite: { appState.toggleTvFavorite(ch) }
                                        )
                                    }
                                }
                            }
                        }
                        #if os(tvOS)
                        .padding(.horizontal, 42)
                        .padding(.vertical, 20)
                        #else
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        #endif
                    }
                    .onChange(of: appState.homeScrollToTopNonce) { _, _ in
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo("tv_home_top", anchor: .top)
                        }
                    }
                }
            }
        }
        .task {
            if appState.tvChannels.isEmpty && !appState.isLoadingTvHome {
                await appState.refreshHome()
            } else if appState.tvEpgMap.isEmpty {
                appState.refreshTvEpg(forceFull: true)
            }
            while !Task.isCancelled {
                clockLabel = tvClockString()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
        .alert("Mise à jour Apple TV v\(appState.availableUpdateVersion ?? "")", isPresented: $showTvUpdateInfo) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Pour installer Pinceflix v\(appState.availableUpdateVersion ?? "") sur Apple TV, ouvrez Sideloadly ou Xcode sur votre Mac/PC avec le fichier Pinceflix-tvOS.ipa de la dernière release GitHub.")
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Circle().fill(Color.white).frame(width: 7, height: 7)
                    Text("BOX TV EN DIRECT")
                        .font(.caption.weight(.black))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color(red: 0.90, green: 0.04, blue: 0.08))
                .clipShape(Capsule())

                Text(clockLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Text("• \(frenchChannels.count) chaînes FR")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                if !appState.tvEpgMap.isEmpty {
                    Text("• Guide EPG actif")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.green)
                }
            }

            Text("Pinceflix TV — \(appState.activeProfile?.name ?? "Chaînes TV")")
                .font(.title2.weight(.black))
                .foregroundStyle(.white)

            Text("Chaînes françaises prioritaires, sports par discipline, guide TV EPG et contrôle du direct • Maintenez OK sur une chaîne pour les Favoris TV.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))

            HStack(spacing: 12) {
                if let last = appState.lastTvChannel {
                    Button {
                        appState.openTvChannel(last)
                    } label: {
                        Label("Reprendre : \(last.name)", systemImage: "play.fill")
                            .font(.subheadline.bold())
                    }
                    #if os(tvOS)
                    .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: true))
                    #else
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.90, green: 0.04, blue: 0.08))
                    #endif
                }

                Button {
                    Task { await appState.refreshHome() }
                    appState.refreshTvEpg(forceFull: true)
                } label: {
                    Label("Actualiser", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                }
                #if os(tvOS)
                .buttonStyle(PinceflixFocusPillButtonStyle())
                #else
                .buttonStyle(.bordered)
                .tint(.white.opacity(0.85))
                #endif
            }

            if !appState.tvStatusMessage.isEmpty {
                Text(appState.tvStatusMessage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.10, green: 0.10, blue: 0.15), Color(red: 0.22, green: 0.06, blue: 0.09)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
        )
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                categoryButton(id: "__all__", label: "Toutes FR (\(frenchChannels.count))", icon: "tv")
                if !appState.tvFavorites.isEmpty {
                    categoryButton(id: "__favs__", label: "Favoris (\(appState.tvFavorites.count))", icon: "star.fill")
                }
                ForEach(appState.tvCategories, id: \.self) { cat in
                    categoryButton(id: cat, label: cat, icon: nil)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var sportDisciplineBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(isSportSelected ? "Disciplines sportives :" : "Accès direct par discipline sportive :")
                .font(.caption.bold())
                .foregroundStyle(.white.opacity(0.72))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(appState.tvSportDisciplines, id: \.self) { disc in
                        let isSel = isSportSelected && appState.tvSelectedSportDiscipline == disc
                        Button {
                            appState.tvSelectedCategory = TvCatalogOrganizer.catSport
                            appState.tvSelectedSportDiscipline = disc
                        } label: {
                            Text(disc).font(.caption.bold())
                        }
                        .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: isSel, horizontalPadding: 14, verticalPadding: 7))
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private func categoryButton(id: String, label: String, icon: String?) -> some View {
        let isSel = (appState.tvSelectedCategory == id)
        Button {
            appState.tvSelectedCategory = id
            if id == TvCatalogOrganizer.catSport {
                appState.tvSelectedSportDiscipline = TvCatalogOrganizer.sportAll
            }
        } label: {
            if let icon {
                Label(label, systemImage: icon).font(.callout.bold())
            } else {
                Text(label).font(.callout.bold())
            }
        }
        .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: isSel, horizontalPadding: 16, verticalPadding: 9))
    }

    @ViewBuilder
    private func updateBanner(version: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mise à jour Pinceflix v\(version) disponible")
                .font(.headline.bold())
                .foregroundStyle(.white)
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
                .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: true))
                #else
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.90, green: 0.04, blue: 0.08))
                #endif

                Button("Plus tard") {
                    appState.updateDismissedForSession = true
                }
                #if os(tvOS)
                .buttonStyle(PinceflixFocusPillButtonStyle())
                #else
                .buttonStyle(.bordered)
                #endif
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(red: 0.16, green: 0.06, blue: 0.08))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(red: 0.90, green: 0.04, blue: 0.08).opacity(0.75), lineWidth: 1.5))
        )
    }
}

struct TvFavoritesView: View {
    @EnvironmentObject var appState: AppState

    private var columns: [GridItem] {
        #if os(tvOS)
        return [GridItem(.adaptive(minimum: 270), spacing: 22)]
        #else
        return [GridItem(.adaptive(minimum: 164), spacing: 14)]
        #endif
    }

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()
            if appState.tvFavorites.isEmpty {
                Text("Aucune chaîne favorite. Appui long sur une chaîne dans « TV en direct » pour l'épingler ici.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(32)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Favoris TV (\(appState.tvFavorites.count))")
                                .font(.title2.weight(.black))
                                .foregroundStyle(.white)
                                .id("tv_favs_top")
                            LazyVGrid(columns: columns, spacing: 18) {
                                ForEach(Array(appState.tvFavorites.enumerated()), id: \.element.uniqueKey) { idx, ch in
                                    TvFreeboxChannelCard(
                                        channel: ch,
                                        displayNumber: ch.channelNumber > 0 ? ch.channelNumber : (idx + 1),
                                        logoUrl: appState.bestLogoForChannel(ch),
                                        epg: appState.epgForChannel(ch),
                                        isFavorite: true,
                                        onTap: { appState.openTvChannel(ch) },
                                        onToggleFavorite: { appState.toggleTvFavorite(ch) }
                                    )
                                }
                            }
                        }
                        .padding(24)
                    }
                    .onChange(of: appState.homeScrollToTopNonce) { _, _ in
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo("tv_favs_top", anchor: .top)
                        }
                    }
                }
            }
        }
    }
}

struct TvSearchView: View {
    @EnvironmentObject var appState: AppState
    @State private var searchDebounceTask: Task<Void, Never>? = nil

    private let quickTags = ["TF1", "Canal+", "beIN", "RMC Sport", "Eurosport", "Foot", "F1", "UFC", "Cinéma", "Info"]

    private var columns: [GridItem] {
        #if os(tvOS)
        return [GridItem(.adaptive(minimum: 270), spacing: 22)]
        #else
        return [GridItem(.adaptive(minimum: 164), spacing: 14)]
        #endif
    }

    private var combinedResults: [TvChannelItem] {
        let q = appState.tvSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let local = q.isEmpty
            ? Array(appState.tvChannels.prefix(48))
            : appState.tvChannels.filter { TvCatalogOrganizer.matchesSearch($0, rawQuery: q) }
        var seen = Set<String>()
        var out: [TvChannelItem] = []
        for ch in (local + appState.tvSearchRemoteResults) {
            if seen.insert(ch.uniqueKey).inserted { out.append(ch) }
        }
        return out
    }

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text("Rechercher une chaîne TV")
                    .font(.title2.weight(.black))
                    .foregroundStyle(.white)

                HStack(spacing: 12) {
                    TextField("Ex. TF1, Canal+, beIN, Foot, F1, UFC, Ciné...", text: $appState.tvSearchQuery)
                        .textFieldStyle(.plain)
                        .submitLabel(.search)
                        .padding(12)
                        .background(Color.white.opacity(0.09))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .onSubmit { runRemoteSearch(immediate: true) }
                        .onChange(of: appState.tvSearchQuery) { _, _ in
                            scheduleDebouncedRemoteSearch()
                        }

                    if !appState.tvSearchQuery.isEmpty {
                        Button("Effacer") { appState.clearTvSearch() }
                            #if os(tvOS)
                            .buttonStyle(PinceflixFocusPillButtonStyle())
                            #else
                            .buttonStyle(.bordered)
                            #endif
                    }
                }

                // Historique + raccourcis rapides chaînes & sports
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(appState.tvRecentSearches, id: \.self) { recent in
                            Button {
                                appState.tvSearchQuery = recent
                                runRemoteSearch(immediate: true)
                            } label: {
                                Label(recent, systemImage: "clock.arrow.circlepath")
                                    .font(.caption.bold())
                            }
                            .buttonStyle(PinceflixFocusPillButtonStyle(
                                isSelected: appState.tvSearchQuery.caseInsensitiveCompare(recent) == .orderedSame,
                                horizontalPadding: 12,
                                verticalPadding: 6
                            ))
                        }
                        ForEach(quickTags, id: \.self) { tag in
                            Button {
                                appState.tvSearchQuery = tag
                                runRemoteSearch(immediate: true)
                            } label: {
                                Text(tag).font(.caption.bold())
                            }
                            .buttonStyle(PinceflixFocusPillButtonStyle(
                                isSelected: appState.tvSearchQuery.caseInsensitiveCompare(tag) == .orderedSame,
                                horizontalPadding: 12,
                                verticalPadding: 6
                            ))
                        }
                    }
                    .padding(.vertical, 2)
                }

                HStack(spacing: 10) {
                    let qTrim = appState.tvSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                    Text(qTrim.isEmpty ? "\(combinedResults.count) chaînes populaires FR • Tapez un nom ou un sport" : "\(combinedResults.count) chaîne(s) pour « \(qTrim) »")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if appState.isSearchingTv {
                        ProgressView().tint(.red).scaleEffect(0.75)
                    }
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 1).id("tv_search_top")
                            LazyVGrid(columns: columns, spacing: 18) {
                                ForEach(Array(combinedResults.enumerated()), id: \.element.uniqueKey) { idx, ch in
                                    TvFreeboxChannelCard(
                                        channel: ch,
                                        displayNumber: ch.channelNumber > 0 ? ch.channelNumber : (idx + 1),
                                        logoUrl: appState.bestLogoForChannel(ch),
                                        epg: appState.epgForChannel(ch),
                                        isFavorite: appState.isTvFavorite(ch),
                                        onTap: {
                                            let qTrim = appState.tvSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                                            if !qTrim.isEmpty { appState.addTvRecentSearch(qTrim) }
                                            appState.openTvChannel(ch)
                                        },
                                        onToggleFavorite: { appState.toggleTvFavorite(ch) }
                                    )
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
                    .onChange(of: appState.homeScrollToTopNonce) { _, _ in
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo("tv_search_top", anchor: .top)
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private func scheduleDebouncedRemoteSearch() {
        searchDebounceTask?.cancel()
        let q = appState.tvSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else {
            appState.tvSearchRemoteResults = []
            appState.isSearchingTv = false
            return
        }
        searchDebounceTask = Task {
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { runRemoteSearch(immediate: false) }
        }
    }

    private func runRemoteSearch(immediate: Bool) {
        let q = appState.tvSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            appState.tvSearchRemoteResults = []
            appState.isSearchingTv = false
            return
        }
        if immediate { appState.addTvRecentSearch(q) }
        appState.isSearchingTv = true
        Task {
            let res = await appState.searchTvChannels(query: q)
            await MainActor.run {
                if appState.tvSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == q {
                    appState.tvSearchRemoteResults = res
                }
                appState.isSearchingTv = false
            }
        }
    }
}
