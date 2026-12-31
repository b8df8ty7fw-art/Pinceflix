import SwiftUI

struct CollectionView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismissCollection
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSizeClass
    #endif
    let row: HomeRow

    @State private var items: [MetaPreview] = []
    @State private var initialCount: Int = 0
    @State private var nextPage: Int = 3
    @State private var isLoadingMore: Bool = false
    @State private var reachedEnd: Bool = false
    @State private var didJumpToContinuation: Bool = false
    #if os(tvOS)
    @FocusState private var focusedItemKey: String?
    #endif

    private var isTV: Bool {
        #if os(tvOS)
        return true
        #else
        return false
        #endif
    }

    private var columns: [GridItem] {
        #if os(tvOS)
        return Array(repeating: GridItem(.flexible(), spacing: 24), count: 6)
        #else
        return [GridItem(.adaptive(minimum: 120), spacing: 14)]
        #endif
    }

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Color.clear.frame(height: 1).id("collection_top")
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.title)
                                    .font(isTV ? .title2.weight(.black) : .title3.weight(.black))
                                    .foregroundStyle(.white)
                                let suiteNote = (initialCount > 0 && items.count > initialCount) ? " • Positionné sur la suite (dès le n° \(initialCount + 1))" : ""
                                Text("\(items.count) titres chargés\(suiteNote)\(reachedEnd ? " • Collection complète" : " • Défilement infini")")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.68))
                            }
                            Spacer(minLength: 8)
                            if initialCount > 0 && items.count > initialCount {
                                Button {
                                    withAnimation(.easeOut(duration: 0.25)) {
                                        proxy.scrollTo("collection_top", anchor: .top)
                                    }
                                    #if os(tvOS)
                                    if let firstKey = items.first?.uniqueKey {
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                                            focusedItemKey = firstKey
                                        }
                                    }
                                    #endif
                                } label: {
                                    Label("Début", systemImage: "arrow.up.to.line")
                                        .font(.caption.bold())
                                }
                                #if os(tvOS)
                                .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 14, verticalPadding: 8))
                                #else
                                .buttonStyle(.bordered)
                                .tint(.white.opacity(0.85))
                                #endif
                            }
                        }
                        .padding(.horizontal, isTV ? 42 : 16)
                        .padding(.top, isTV ? 12 : 4)
                        #if os(tvOS)
                        .focusSection()
                        #endif

                        LazyVGrid(columns: columns, spacing: isTV ? 28 : 16) {
                            ForEach(items, id: \.uniqueKey) { item in
                                NavigationLink(destination: DetailView(preview: item)) {
                                    PosterCardView(item: item)
                                }
                                .id(item.uniqueKey)
                                #if os(tvOS)
                                .focused($focusedItemKey, equals: item.uniqueKey)
                                .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 10))
                                #else
                                .buttonStyle(.plain)
                                #endif
                                .onAppear {
                                    if item.uniqueKey == items.last?.uniqueKey && !isLoadingMore && !reachedEnd {
                                        Task { await loadMore() }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, isTV ? 42 : 16)
                        #if os(tvOS)
                        .focusSection()
                        #endif

                        HStack {
                            Spacer()
                            if isLoadingMore {
                                HStack(spacing: 10) {
                                    ProgressView().tint(.red)
                                    Text("Chargement de titres supplémentaires...")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } else if !reachedEnd {
                                Button {
                                    Task { await loadMore() }
                                } label: {
                                    Label("Charger plus de titres", systemImage: "plus.circle.fill")
                                        .font(.subheadline.bold())
                                }
                                #if os(tvOS)
                                .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: true, horizontalPadding: 20, verticalPadding: 12))
                                #else
                                .buttonStyle(.borderedProminent)
                                .tint(AppBrandTheme.accent)
                                #endif
                            } else {
                                Text("Fin de la collection (\(items.count) titres)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 24)
                    }
                }
                .task(id: row.id) {
                    if items.isEmpty {
                        let kids = appState.activeProfileIsKidsMode
                        let base = row.items.filter { !appState.isDisliked($0) && (!kids || StremioClient.isAllowedInKidsMode($0)) }
                        items = base
                        initialCount = base.count
                    }
                    // Charge immédiatement la suite et positionne directement après la dernière affiche de l'accueil
                    await loadMore()
                    if !didJumpToContinuation {
                        didJumpToContinuation = true
                        let targetIdx = (items.count > initialCount) ? initialCount : max(0, items.count - 1)
                        if items.indices.contains(targetIdx) {
                            let targetKey = items[targetIdx].uniqueKey
                            try? await Task.sleep(nanoseconds: 90_000_000)
                            proxy.scrollTo(targetKey, anchor: .top)
                            #if os(tvOS)
                            focusedItemKey = targetKey
                            #endif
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
                    .onTapGesture { dismissCollection() }
                    .accessibilityLabel("Fermer la collection")
                Spacer()
                Color.clear
                    .frame(width: hSizeClass == .regular ? 44 : 22)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { dismissCollection() }
                    .accessibilityLabel("Fermer la collection")
            }
            .ignoresSafeArea(edges: .vertical)
            #endif
        }
        .navigationTitle(row.title)
        .onAppear {
            appState.rememberCollectionOrigin(homeRowId: row.id)
        }
        .onDisappear {
            appState.restoreCollectionOriginToHome()
        }
    }

    private func loadMore() async {
        guard !isLoadingMore && !reachedEnd && nextPage <= 30 else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let p = nextPage
        nextPage += 2
        let kids = appState.activeProfileIsKidsMode
        async let a = StremioClient.shared.fetchCollectionPage(rowId: row.id, type: row.type, page: p, apiKey: appState.effectiveTmdbApiKey, addonBaseUrl: appState.activeBaseURL, kidsMode: kids)
        async let b = StremioClient.shared.fetchCollectionPage(rowId: row.id, type: row.type, page: p + 1, apiKey: appState.effectiveTmdbApiKey, addonBaseUrl: appState.activeBaseURL, kidsMode: kids)
        let (batchA, batchB) = await (a, b)
        let batch = batchA + batchB
        var existing = Set(items.map(\.uniqueKey))
        let fresh = batch.filter { ($0.poster != nil || $0.background != nil) && !appState.isDisliked($0) && existing.insert($0.uniqueKey).inserted }
        if fresh.isEmpty {
            reachedEnd = true
        } else {
            items.append(contentsOf: fresh)
        }
    }
}
