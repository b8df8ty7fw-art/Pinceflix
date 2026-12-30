import SwiftUI

/// Cache partagé en mémoire pour l'index A–Z Alphanéma (chargé une seule fois depuis le bundle).
final class AlphanemaIndexStore {
    static let shared = AlphanemaIndexStore()
    private let lock = NSLock()
    private var cached: [AlphanemaDirectorEntry]?

    func loadAll() async -> [AlphanemaDirectorEntry] {
        lock.lock()
        if let hit = cached {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let loaded: [AlphanemaDirectorEntry] = await Task.detached(priority: .userInitiated) {
            guard let url = Bundle.main.url(forResource: "alphanema-directors", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let parsed = try? JSONSerialization.jsonObject(with: data) else {
                return []
            }
            let raw: [[String: Any]]
            if let dict = parsed as? [String: Any], let arr = dict["directors"] as? [[String: Any]] {
                raw = arr
            } else if let arr = parsed as? [[String: Any]] {
                raw = arr
            } else {
                return []
            }
            var list: [AlphanemaDirectorEntry] = []
            list.reserveCapacity(raw.count)
            for item in raw {
                guard let name = (item["n"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty else { continue }
                let tmdbId = (item["t"] as? Int).flatMap { $0 > 0 ? $0 : nil }
                let qid = (item["q"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                list.append(AlphanemaDirectorEntry(name: name, tmdbId: tmdbId, wikidataId: qid?.isEmpty == true ? nil : qid))
            }
            return list
        }.value

        lock.lock()
        cached = loaded
        lock.unlock()
        return loaded
    }
}

/// Section « Alphanéma » : répertoire cinéphile exhaustif A–Z des réalisateurs (liste épurée, nom seul -> filmographie complète).
struct AlphanemaView: View {
    @EnvironmentObject var appState: AppState
    @State private var allDirectors: [AlphanemaDirectorEntry] = []
    @State private var isLoadingIndex: Bool = true
    @State private var selectedLetter: String = "ALL"
    @State private var searchQuery: String = ""
    @State private var remoteResults: [AlphanemaDirectorEntry] = []
    @State private var isSearchingRemote: Bool = false
    @State private var visibleLimit: Int = 260
    @State private var lastSelectedDirectorId: String? = nil
    #if os(tvOS)
    @FocusState private var focusedDirectorId: String?
    #endif

    private let letters: [String] = ["ALL"] + (65...90).map { String(UnicodeScalar($0)!) } + ["#"]

    private var isTV: Bool {
        #if os(tvOS)
        return true
        #else
        return false
        #endif
    }

    private func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredDirectors: [AlphanemaDirectorEntry] {
        let q = fold(searchQuery)
        var base: [AlphanemaDirectorEntry]
        if !q.isEmpty {
            base = allDirectors.filter { fold($0.name).contains(q) }
            if !remoteResults.isEmpty {
                var seen = Set(base.map { fold($0.name) })
                for r in remoteResults {
                    if seen.insert(fold(r.name)).inserted {
                        base.append(r)
                    }
                }
                base.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            }
        } else if selectedLetter == "ALL" {
            base = allDirectors
        } else {
            base = allDirectors.filter { $0.letter == selectedLetter }
        }
        return base
    }

    var body: some View {
        #if os(tvOS)
        alphanemaBody
        #else
        NavigationStack {
            alphanemaBody
        }
        #endif
    }

    private var alphanemaBody: some View {
        let hPad: CGFloat = isTV ? 42 : 16
        let list = filteredDirectors
        let displayed = Array(list.prefix(visibleLimit))

        return ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                #if os(iOS)
                HStack {
                    PinceflixBrandView(height: 26)
                    Spacer()
                    TopBarProfileButton()
                }
                .padding(.horizontal, hPad)
                .padding(.top, 8)
                #endif

                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("Alphanéma")
                        .font(isTV ? .largeTitle.weight(.black) : .title2.weight(.black))
                        .foregroundStyle(.white)
                    Spacer()
                    if !isLoadingIndex {
                        Text("\(list.count) réalisateur\(list.count > 1 ? "s" : "")")
                            .font(.caption.bold())
                            .foregroundStyle(AppBrandTheme.accent)
                    }
                }
                .padding(.horizontal, hPad)
                .padding(.top, isTV ? 14 : 2)

                // Champ de recherche rapide (filtre local instantané + recherche mondiale TMDB/Wikidata pour réalisateurs de niche)
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Rechercher un réalisateur (connu, culte, niche…)", text: $searchQuery)
                        .foregroundStyle(.white)
                        .autocorrectionDisabled()
                    if isSearchingRemote {
                        ProgressView().scaleEffect(0.75).tint(AppBrandTheme.accent)
                    } else if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                            remoteResults = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, isTV ? 12 : 9)
                .background(Color.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
                .padding(.horizontal, hPad)

                // Barre alphabétique A–Z
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: isTV ? 8 : 6) {
                        ForEach(letters, id: \.self) { ltr in
                            let isSel = (searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && selectedLetter == ltr)
                            Button(ltr == "ALL" ? "Tous" : ltr) {
                                appState.recordUserActivity()
                                searchQuery = ""
                                remoteResults = []
                                selectedLetter = ltr
                                visibleLimit = 260
                            }
                            .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: isSel, horizontalPadding: isTV ? 14 : 11, verticalPadding: isTV ? 8 : 6))
                        }
                    }
                    .padding(.horizontal, hPad)
                    .padding(.vertical, 4)
                }
                #if os(tvOS)
                .focusSection()
                #endif

                if isLoadingIndex {
                    Spacer()
                    HStack(spacing: 12) {
                        ProgressView().tint(AppBrandTheme.accent)
                        Text("Chargement du répertoire Alphanéma...")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer()
                } else if displayed.isEmpty {
                    Spacer()
                    Text(isSearchingRemote ? "Recherche mondiale en cours..." : "Aucun réalisateur trouvé.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollViewReader { listProxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: isTV ? 6 : 2) {
                                ForEach(displayed) { entry in
                                    let member = CastMember(
                                        id: "alpha_\(entry.id)",
                                        name: entry.name,
                                        roleFr: "Réalisateur",
                                        character: nil,
                                        photoUrl: nil,
                                        tmdbPersonId: entry.tmdbId,
                                        wikidataId: entry.wikidataId,
                                        isDirectorMode: true
                                    )
                                    NavigationLink(destination: PersonDetailView(person: member)) {
                                        HStack {
                                            Text(entry.name)
                                                .font(isTV ? .headline.weight(.semibold) : .body.weight(.medium))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.caption.bold())
                                                .foregroundStyle(.white.opacity(0.35))
                                        }
                                        .padding(.horizontal, isTV ? 18 : 14)
                                        .padding(.vertical, isTV ? 13 : 12)
                                        .background(Color.white.opacity(0.035))
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }
                                    .id(entry.id)
                                    #if os(tvOS)
                                    .focused($focusedDirectorId, equals: entry.id)
                                    .buttonStyle(PinceflixFocusCardButtonStyle(cornerRadius: 10))
                                    #else
                                    .buttonStyle(.plain)
                                    #endif
                                    .simultaneousGesture(TapGesture().onEnded {
                                        lastSelectedDirectorId = entry.id
                                    })
                                    .onAppear {
                                        if entry.id == displayed.last?.id && visibleLimit < list.count {
                                            visibleLimit += 260
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, hPad)
                            .padding(.bottom, 32)
                        }
                        #if os(tvOS)
                        .focusSection()
                        #endif
                        .onAppear {
                            if let targetId = lastSelectedDirectorId {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                    listProxy.scrollTo(targetId, anchor: .center)
                                    #if os(tvOS)
                                    focusedDirectorId = targetId
                                    #endif
                                }
                            }
                        }
                    }
                }
            }
        }
        .task {
            if allDirectors.isEmpty {
                isLoadingIndex = true
                allDirectors = await AlphanemaIndexStore.shared.loadAll()
                isLoadingIndex = false
            }
        }
        .task(id: searchQuery) {
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else {
                remoteResults = []
                isSearchingRemote = false
                return
            }
            visibleLimit = 260
            try? await Task.sleep(nanoseconds: 380_000_000)
            guard !Task.isCancelled else { return }
            isSearchingRemote = true
            let res = await StremioClient.shared.searchRemoteDirectors(query: trimmed, apiKey: appState.effectiveTmdbApiKey)
            guard !Task.isCancelled else { return }
            remoteResults = res
            isSearchingRemote = false
        }
    }
}
