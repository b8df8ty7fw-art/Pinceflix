import SwiftUI
#if canImport(UIKit)
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Détecteur global d'activité (tactile, molette/trackpad, clavier et télécommande Siri Remote)
/// attaché à la fenêtre UIWindow pour réinitialiser le minuteur d'écran de veille à chaque interaction
/// sans jamais bloquer ni retarder aucun geste SwiftUI/UIKit.
private final class ScreensaverActivityRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var onActivity: (() -> Void)?
    private var lastReportedUptime: TimeInterval = 0

    private func reportThrottledActivity() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastReportedUptime >= 0.5 {
            lastReportedUptime = now
            onActivity?()
        }
    }

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        #if os(iOS)
        requiresExclusiveTouchType = false
        #endif
        #if os(tvOS)
        allowedPressTypes = [
            NSNumber(value: UIPress.PressType.upArrow.rawValue),
            NSNumber(value: UIPress.PressType.downArrow.rawValue),
            NSNumber(value: UIPress.PressType.leftArrow.rawValue),
            NSNumber(value: UIPress.PressType.rightArrow.rawValue),
            NSNumber(value: UIPress.PressType.select.rawValue),
            NSNumber(value: UIPress.PressType.menu.rawValue),
            NSNumber(value: UIPress.PressType.playPause.rawValue)
        ]
        #endif
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        reportThrottledActivity()
        state = .failed
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        reportThrottledActivity()
        state = .failed
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        reportThrottledActivity()
        state = .failed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}

private struct ScreensaverActivityMonitor: UIViewRepresentable {
    let onActivity: () -> Void

    final class HostView: UIView {
        var onActivity: (() -> Void)?
        private weak var attachedWindow: UIWindow?
        private var recognizer: ScreensaverActivityRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachIfNeeded()
        }

        func attachIfNeeded() {
            guard let win = window else { return }
            if attachedWindow === win, let rec = recognizer {
                rec.onActivity = onActivity
                return
            }
            if let oldWin = attachedWindow, let oldRec = recognizer {
                oldWin.removeGestureRecognizer(oldRec)
            }
            let rec = ScreensaverActivityRecognizer(target: nil, action: nil)
            rec.onActivity = onActivity
            win.addGestureRecognizer(rec)
            attachedWindow = win
            recognizer = rec
        }

        deinit {
            if let oldWin = attachedWindow, let oldRec = recognizer {
                oldWin.removeGestureRecognizer(oldRec)
            }
        }
    }

    func makeUIView(context: Context) -> HostView {
        let v = HostView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        v.onActivity = onActivity
        return v
    }

    func updateUIView(_ uiView: HostView, context: Context) {
        uiView.onActivity = onActivity
        uiView.attachIfNeeded()
    }
}
#endif

/// Icône vectorielle CinéChat : seau de pop-corn rayé avec micro qui dépasse
struct CineChatPopcornMicIcon: View {
    var size: CGFloat = 18
    var body: some View {
        Canvas { ctx, sz in
            let sx = sz.width / 24.0
            let sy = sz.height / 24.0
            let stroke = StrokeStyle(lineWidth: max(1.4, 1.85 * min(sx, sy)), lineCap: .round, lineJoin: .round)

            var mic = Path()
            mic.addRoundedRect(in: CGRect(x: 9.5 * sx, y: 2.2 * sy, width: 5.0 * sx, height: 7.0 * sy), cornerSize: CGSize(width: 2.5 * sx, height: 2.5 * sy))
            ctx.stroke(mic, with: .foreground, style: stroke)

            var arc = Path()
            arc.addArc(center: CGPoint(x: 12.0 * sx, y: 7.4 * sy), radius: 4.4 * min(sx, sy), startAngle: .degrees(10), endAngle: .degrees(170), clockwise: false)
            ctx.stroke(arc, with: .foreground, style: stroke)

            var bucket = Path()
            bucket.move(to: CGPoint(x: 5.5 * sx, y: 11.5 * sy))
            bucket.addLine(to: CGPoint(x: 18.5 * sx, y: 11.5 * sy))
            bucket.addLine(to: CGPoint(x: 17.0 * sx, y: 21.0 * sy))
            bucket.addQuadCurve(to: CGPoint(x: 15.6 * sx, y: 22.0 * sy), control: CGPoint(x: 16.8 * sx, y: 22.0 * sy))
            bucket.addLine(to: CGPoint(x: 8.4 * sx, y: 22.0 * sy))
            bucket.addQuadCurve(to: CGPoint(x: 7.0 * sx, y: 21.0 * sy), control: CGPoint(x: 7.2 * sx, y: 22.0 * sy))
            bucket.closeSubpath()
            bucket.move(to: CGPoint(x: 9.5 * sx, y: 11.5 * sy))
            bucket.addLine(to: CGPoint(x: 10.2 * sx, y: 22.0 * sy))
            bucket.move(to: CGPoint(x: 14.5 * sx, y: 11.5 * sy))
            bucket.addLine(to: CGPoint(x: 13.8 * sx, y: 22.0 * sy))
            ctx.stroke(bucket, with: .foreground, style: stroke)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

#if os(tvOS)
private enum TVMainTab: String, CaseIterable, Identifiable {
    case home = "Accueil"
    case favorites = "Ma liste"
    case calendar = "Calendrier"
    case search = "Recherche"
    case random = "Au hasard"
    case cinechat = "CinéChat"
    case alphanema = "Alphanéma"
    case settings = "Mon PirateFlix"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .favorites: return "bookmark.fill"
        case .calendar: return "calendar"
        case .search: return "magnifyingglass"
        case .random: return "shuffle"
        case .cinechat: return "mic.fill"
        case .alphanema: return "film"
        case .settings: return "person.crop.circle"
        }
    }
}

private enum TVTopBarTarget: Hashable {
    case tab(TVMainTab)
    case profile
}

/// Coque principale Apple TV avec une seule barre de navigation tout en haut :
/// [PINCEFLIX à gauche] — [Accueil | Ma liste | Recherche | Au hasard | Mon Pinceflix au centre] — [Icône profil tout en haut à droite]
private struct TVRootShell: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedTab: TVMainTab = .home
    @FocusState private var focusedTopTarget: TVTopBarTarget?
    @State private var lastStableTopTarget: TVTopBarTarget? = nil
    @State private var lastTopStepUptime: TimeInterval = 0
    @State private var isClampingTopFocus: Bool = false
    @State private var justReturnedToTopBar: Bool = false

    /// Verrou strict 1-case-par-impulsion pour la barre supérieure Apple TV (Siri Remote) :
    /// absorbe les sauts de 2-3 cases dus à l'inertie tactile de la télécommande et garantit toujours 1 déplacement = 1 seule case !
    private func enforceSingleStepTopBarFocus(oldTarget: TVTopBarTarget?, newTarget: TVTopBarTarget?, activeTabs: [TVMainTab]) {
        guard !isClampingTopFocus else { return }
        guard let newT = newTarget else {
            lastStableTopTarget = nil
            return
        }
        let order: [TVTopBarTarget] = activeTabs.map { .tab($0) } + [.profile]
        guard let newIdx = order.firstIndex(of: newT) else { return }
        guard let prevT = oldTarget ?? lastStableTopTarget, let oldIdx = order.firstIndex(of: prevT) else {
            lastStableTopTarget = newT
            lastTopStepUptime = ProcessInfo.processInfo.systemUptime
            return
        }
        if newIdx == oldIdx { return }

        let now = ProcessInfo.processInfo.systemUptime
        let delta = newIdx - oldIdx

        // 1) Si la télécommande a sauté 2 ou 3 cases d'un coup -> ramener exactement à oldIdx ± 1 !
        if abs(delta) > 1 {
            let clamped = order[oldIdx + (delta > 0 ? 1 : -1)]
            isClampingTopFocus = true
            focusedTopTarget = clamped
            lastStableTopTarget = clamped
            lastTopStepUptime = now
            DispatchQueue.main.async { isClampingTopFocus = false }
            return
        }

        // 2) Si une 2e impulsion d'inertie arrive < 175 ms après le pas précédent -> absorber et rester sur prevT !
        if now - lastTopStepUptime < 0.175 {
            isClampingTopFocus = true
            focusedTopTarget = prevT
            DispatchQueue.main.async { isClampingTopFocus = false }
            return
        }

        lastStableTopTarget = newT
        lastTopStepUptime = now
    }

    private func handleTvMenuBack() {
        appState.recordUserActivity()
        if focusedTopTarget == nil {
            // Descendu dans la page -> remonte tout en haut et ramène le focus sur la barre supérieure (sans quitter l'app !)
            appState.clearRememberedHomeCard()
            appState.homeScrollToTopNonce += 1
            justReturnedToTopBar = true
            focusedTopTarget = .tab(selectedTab)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                justReturnedToTopBar = false
            }
        } else if selectedTab != .home {
            // Déjà sur la barre supérieure sur un autre onglet -> revient sur Accueil / TV en direct tout en haut
            selectedTab = .home
            appState.clearRememberedHomeCard()
            appState.homeScrollToTopNonce += 1
            justReturnedToTopBar = true
            focusedTopTarget = .tab(.home)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                justReturnedToTopBar = false
            }
        }
    }

    var body: some View {
        let tvProfile = appState.activeProfileIsTvMode
        let activeTabs: [TVMainTab] = tvProfile
            ? [.home, .favorites, .search, .settings]
            : TVMainTab.allCases
        let shouldInterceptMenu = (focusedTopTarget == nil) || (selectedTab != .home) || justReturnedToTopBar

        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    HStack(spacing: 6) {
                        PirateFlixBrandView(height: 24)
                        if tvProfile {
                            Text("TV")
                                .font(.caption2.weight(.black))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(AppBrandTheme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 10)

                    HStack(spacing: 8) {
                        ForEach(activeTabs) { tab in
                            let isSelected = (selectedTab == tab)
                            let labelText: String = {
                                if !tvProfile {
                                    return tab == .settings ? appState.brandName : tab.rawValue
                                }
                                switch tab {
                                case .home: return "TV en direct"
                                case .favorites: return "Favoris TV"
                                case .calendar: return "Calendrier"
                                case .search: return "Chaînes"
                                case .random: return "Au hasard"
                                case .cinechat: return "CinéChat"
                                case .alphanema: return "Alphanéma"
                                case .settings: return appState.brandName
                                }
                            }()
                            let labelIcon: String = {
                                if !tvProfile { return tab.icon }
                                switch tab {
                                case .home: return "tv.fill"
                                case .favorites: return "star.fill"
                                case .calendar: return "calendar"
                                case .search: return "magnifyingglass"
                                case .random: return "shuffle"
                                case .cinechat: return "mic.fill"
                                case .alphanema: return "film"
                                case .settings: return "person.crop.circle"
                                }
                            }()
                            Button {
                                appState.recordUserActivity()
                                if selectedTab == .home && tab == .home {
                                    appState.homeScrollToTopNonce += 1
                                }
                                selectedTab = tab
                            } label: {
                                HStack(spacing: 6) {
                                    if tab == .cinechat {
                                        CineChatPopcornMicIcon(size: 16)
                                    } else {
                                        Image(systemName: labelIcon)
                                    }
                                    Text(labelText)
                                }
                                .font(.subheadline.bold())
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            .focused($focusedTopTarget, equals: .tab(tab))
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: isSelected, horizontalPadding: 12, verticalPadding: 9))
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }

                    Spacer(minLength: 10)

                    // Extrémité tout en haut à droite : pseudo complet sans jamais tronquer ni passer à la ligne
                    TopBarProfileButton()
                        .focused($focusedTopTarget, equals: .profile)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, 30)
                .padding(.top, 20)
                .padding(.bottom, 12)
                .background(Color(red: 0.04, green: 0.04, blue: 0.06))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                }
                .focusSection()
                .onChange(of: focusedTopTarget) { oldVal, newVal in
                    appState.recordUserActivity()
                    enforceSingleStepTopBarFocus(oldTarget: oldVal, newTarget: newVal, activeTabs: activeTabs)
                }

                Group {
                    if tvProfile {
                        switch selectedTab {
                        case .home:
                            TvFreeboxHomeView()
                        case .favorites:
                            TvFavoritesView()
                        case .search:
                            TvSearchView()
                        default:
                            SettingsView()
                        }
                    } else {
                        switch selectedTab {
                        case .home:
                            HomeView()
                        case .favorites:
                            FavoritesView()
                        case .calendar:
                            CalendarView()
                        case .search:
                            SearchView()
                        case .random:
                            RandomPickerView()
                        case .cinechat:
                            CineChatView()
                        case .alphanema:
                            AlphanemaView()
                        case .settings:
                            SettingsView()
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea())
            .onExitCommand(perform: shouldInterceptMenu ? { handleTvMenuBack() } : nil)
        }
        .onChange(of: appState.activeProfileId) { _, _ in
            appState.recordUserActivity()
            selectedTab = .home
        }
        .onChange(of: appState.tvModeVersion) { _, _ in
            if appState.activeProfileIsTvMode && (selectedTab == .random || selectedTab == .cinechat || selectedTab == .calendar || selectedTab == .alphanema) {
                selectedTab = .home
            }
        }
        .onChange(of: focusedTopTarget) { oldTarget, target in
            if oldTarget == nil && target != nil && selectedTab == .home && !appState.isRestoringHomeCard {
                appState.homeScrollToTopNonce += 1
            }
        }
        .onChange(of: appState.returnToHomeTrigger) { _, _ in
            appState.recordUserActivity()
            if appState.openedDetailFromRandom {
                selectedTab = .random
                appState.focusRandomRollNonce &+= 1
                return
            }
            selectedTab = .home
            if appState.lastOpenedHomeCardId != nil {
                appState.restoreHomeCardNonce &+= 1
            } else {
                appState.homeScrollToTopNonce += 1
                focusedTopTarget = .tab(.home)
            }
        }
    }
}
#endif

#if os(iOS)
final class OrientationLockManager {
    static let shared = OrientationLockManager()
    var supportedMask: UIInterfaceOrientationMask = .allButUpsideDown

    @MainActor
    func lockLandscape() {
        supportedMask = .landscape
        applyMask(.landscape)
    }

    @MainActor
    func unlockAll() {
        supportedMask = .allButUpsideDown
        applyMask(.allButUpsideDown)
    }

    @MainActor
    private func applyMask(_ mask: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        for win in scene.windows {
            win.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
        scene.requestGeometryUpdate(prefs) { _ in }
    }
}

final class PirateFlixAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLockManager.shared.supportedMask
    }
}
#endif

@main
struct PirateFlixApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(PirateFlixAppDelegate.self) private var appDelegate
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var appState = AppState()
    @State private var didRunInitialNuvioSync = false
    @State private var iosSelectedTab: Int = 0
    @State private var iosScrubTabId: Int? = nil
    @State private var iosBarWidth: CGFloat = 320
    @State private var iosEdgeSwipeTab: (id: Int, title: String, isNext: Bool)? = nil

    init() {
        // Cache HTTP généreux (100 Mo RAM / 300 Mo disque) pour un chargement instantané des affiches 4K
        URLCache.shared = URLCache(
            memoryCapacity: 100 * 1024 * 1024,
            diskCapacity: 300 * 1024 * 1024
        )
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Color(red: 0.04, green: 0.04, blue: 0.06).ignoresSafeArea()

                // Garder l'interface principale montée en arrière-plan lors de l'ouverture de « Qui est-ce ? » :
                // zéro destruction de hiérarchie, zéro écran noir / flash HDR au changement de profil !
                if appState.activeProfile != nil {
                    let pickerVisible = appState.showProfilePicker || appState.showIntroNow
                    Group {
                        #if os(tvOS)
                        TVRootShell()
                        #else
                        let tvProfile = appState.activeProfileIsTvMode
                        let mobileTabs: [(id: Int, title: String, icon: String)] = tvProfile ? [
                            (0, "TV direct", "tv.fill"),
                            (1, "Favoris", "star.fill"),
                            (2, "Chaînes", "magnifyingglass"),
                            (4, appState.brandName, "person.crop.circle")
                        ] : [
                            (0, "Accueil", "house.fill"),
                            (1, "Ma liste", "bookmark.fill"),
                            (5, "Calendrier", "calendar"),
                            (2, "Recherche", "magnifyingglass"),
                            (3, "Au hasard", "shuffle"),
                            (7, "CinéChat", "cinechat_custom"),
                            (6, "Alphanéma", "film"),
                            (4, appState.brandName, "person.crop.circle")
                        ]
                        VStack(spacing: 0) {
                            ZStack(alignment: .bottom) {
                                GeometryReader { pageGeo in
                                    Group {
                                        if tvProfile {
                                            switch iosSelectedTab {
                                            case 1: TvFavoritesView()
                                            case 2: TvSearchView()
                                            case 4: SettingsView()
                                            default: TvFreeboxHomeView()
                                            }
                                        } else {
                                            switch iosSelectedTab {
                                            case 1: FavoritesView()
                                            case 5: CalendarView()
                                            case 2: SearchView()
                                            case 3: RandomPickerView()
                                            case 7: CineChatView()
                                            case 6: AlphanemaView()
                                            case 4: SettingsView()
                                            default: HomeView()
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .simultaneousGesture(
                                        DragGesture(minimumDistance: 24, coordinateSpace: .local)
                                            .onChanged { val in
                                                // Balayage bord-d'écran gauche/droite (zéro conflit avec les carrousels d'affiches !)
                                                let sx = val.startLocation.x
                                                let w = max(1, pageGeo.size.width)
                                                guard sx < 44 || sx > (w - 44) else { return }
                                                let dx = val.translation.width
                                                let dy = val.translation.height
                                                guard abs(dx) > abs(dy) * 1.5 else { return }
                                                guard let curIdx = mobileTabs.firstIndex(where: { $0.id == iosSelectedTab }) else { return }
                                                let nextIdx = dx < 0 ? (curIdx + 1) : (curIdx - 1)
                                                if abs(dx) >= 56, mobileTabs.indices.contains(nextIdx) {
                                                    let cand = mobileTabs[nextIdx]
                                                    if iosEdgeSwipeTab?.id != cand.id {
                                                        iosEdgeSwipeTab = (cand.id, cand.title, dx < 0)
                                                        #if os(iOS)
                                                        UISelectionFeedbackGenerator().selectionChanged()
                                                        #endif
                                                    }
                                                } else {
                                                    iosEdgeSwipeTab = nil
                                                }
                                            }
                                            .onEnded { _ in
                                                if let target = iosEdgeSwipeTab {
                                                    appState.recordUserActivity()
                                                    withAnimation(.easeInOut(duration: 0.18)) {
                                                        iosSelectedTab = target.id
                                                    }
                                                }
                                                iosEdgeSwipeTab = nil
                                            }
                                    )
                                }

                                // Bulle flottante pendant le glissement tactile sur la barre basse ou les bords d'écran
                                if let scrubId = iosScrubTabId, let tab = mobileTabs.first(where: { $0.id == scrubId }) {
                                    HStack(spacing: 8) {
                                        if tab.icon == "cinechat_custom" {
                                            CineChatPopcornMicIcon(size: 16)
                                        } else {
                                            Image(systemName: tab.icon)
                                                .font(.system(size: 15, weight: .bold))
                                        }
                                        Text(tab.title)
                                            .font(.subheadline.weight(.black))
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 9)
                                    .background(Color(red: 0.04, green: 0.08, blue: 0.13).opacity(0.96))
                                    .overlay(Capsule().stroke(AppBrandTheme.accentBright, lineWidth: 1.5))
                                    .clipShape(Capsule())
                                    .shadow(radius: 14)
                                    .padding(.bottom, 14)
                                    .allowsHitTesting(false)
                                } else if let edgeT = iosEdgeSwipeTab {
                                    Text(edgeT.isNext ? "\(edgeT.title) →" : "← \(edgeT.title)")
                                        .font(.subheadline.weight(.black))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 9)
                                        .background(Color(red: 0.04, green: 0.08, blue: 0.13).opacity(0.96))
                                        .overlay(Capsule().stroke(AppBrandTheme.accentBright, lineWidth: 1.5))
                                        .clipShape(Capsule())
                                        .shadow(radius: 14)
                                        .padding(.bottom, 14)
                                        .allowsHitTesting(false)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                            // Barre de navigation basse tactile avec glissement du doigt (scrubbing) + bascule automatique au relâchement !
                            HStack(spacing: 4) {
                                ForEach(mobileTabs, id: \.id) { tab in
                                    let isScrubbingThis = iosScrubTabId == tab.id
                                    let isSelected = (iosScrubTabId != nil) ? isScrubbingThis : (iosSelectedTab == tab.id)
                                    Button {
                                        appState.recordUserActivity()
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            iosSelectedTab = tab.id
                                        }
                                    } label: {
                                        HStack(spacing: isSelected ? 5 : 0) {
                                            if tab.icon == "cinechat_custom" {
                                                CineChatPopcornMicIcon(size: 18)
                                            } else {
                                                Image(systemName: tab.icon)
                                                    .font(.system(size: 17, weight: isSelected ? .bold : .medium))
                                            }
                                            if isSelected {
                                                Text(tab.title)
                                                    .font(.system(size: 11.5, weight: .bold))
                                                    .lineLimit(1)
                                                    .fixedSize(horizontal: true, vertical: false)
                                            }
                                        }
                                        .foregroundStyle(isSelected ? .white : Color.white.opacity(0.60))
                                        .frame(maxWidth: isSelected ? nil : .infinity)
                                        .frame(minHeight: 40)
                                        .padding(.horizontal, isSelected ? 12 : 4)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule(style: .continuous)
                                                .fill(isScrubbingThis ? AppBrandTheme.accent.opacity(0.45) : (isSelected ? AppBrandTheme.accent.opacity(0.28) : Color.clear))
                                                .overlay(
                                                    Capsule(style: .continuous)
                                                        .stroke(isScrubbingThis ? Color.white.opacity(0.85) : (isSelected ? AppBrandTheme.accentBright.opacity(0.60) : Color.clear), lineWidth: isScrubbingThis ? 1.5 : 1)
                                                )
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(tab.title)
                                    .accessibilityAddTraits(iosSelectedTab == tab.id ? .isSelected : [])
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.top, 6)
                            .padding(.bottom, 4)
                            .background(
                                GeometryReader { g in
                                    Color.clear
                                        .onAppear { iosBarWidth = max(1, g.size.width) }
                                        .onChange(of: g.size.width) { _, w in iosBarWidth = max(1, w) }
                                }
                            )
                            .highPriorityGesture(
                                DragGesture(minimumDistance: 8, coordinateSpace: .local)
                                    .onChanged { val in
                                        let w = max(1, iosBarWidth)
                                        let frac = min(0.9999, max(0, val.location.x / w))
                                        let idx = min(mobileTabs.count - 1, max(0, Int(frac * CGFloat(mobileTabs.count))))
                                        let tabId = mobileTabs[idx].id
                                        if iosScrubTabId != tabId {
                                            withAnimation(.easeOut(duration: 0.12)) {
                                                iosScrubTabId = tabId
                                            }
                                            #if os(iOS)
                                            UISelectionFeedbackGenerator().selectionChanged()
                                            #endif
                                        }
                                    }
                                    .onEnded { _ in
                                        if let target = iosScrubTabId {
                                            appState.recordUserActivity()
                                            withAnimation(.easeInOut(duration: 0.18)) {
                                                iosSelectedTab = target
                                            }
                                        }
                                        iosScrubTabId = nil
                                    }
                            )
                            .background(
                                AppBrandTheme.bg.opacity(0.98)
                                    .overlay(alignment: .top) {
                                        Rectangle()
                                            .fill(Color.white.opacity(0.10))
                                            .frame(height: 0.5)
                                    }
                                    .ignoresSafeArea(edges: .bottom)
                            )
                        }
                        .onChange(of: iosSelectedTab) { _, _ in
                            appState.recordUserActivity()
                        }
                        .onChange(of: appState.tvModeVersion) { _, _ in
                            if appState.activeProfileIsTvMode && (iosSelectedTab == 3 || iosSelectedTab == 5 || iosSelectedTab == 6 || iosSelectedTab == 7) {
                                iosSelectedTab = 0
                            }
                        }
                        .onChange(of: appState.returnToHomeTrigger) { _, _ in
                            if appState.openedDetailFromRandom {
                                iosSelectedTab = 3
                                appState.focusRandomRollNonce &+= 1
                            } else {
                                iosSelectedTab = 0
                            }
                        }
                        #endif
                    }
                    .opacity(pickerVisible ? 0.0 : 1.0)
                    .scaleEffect(appState.showIntroNow ? 1.018 : 1.0)
                    .animation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.85), value: appState.showIntroNow)
                    .allowsHitTesting(!pickerVisible)
                    .disabled(pickerVisible)
                    .accessibilityHidden(pickerVisible)
                    .fullScreenCover(item: $appState.activeTvPlayback) { req in
                        PlayerScreen(request: req)
                            .id(req.id)
                            .environmentObject(appState)
                    }
                }

                if !appState.showIntroNow && (appState.showProfilePicker || appState.activeProfile == nil) {
                    ProfilePickerView()
                        .transition(.opacity)
                        .zIndex(5)
                }

                if appState.showIntroNow {
                    IntroView {
                        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.85)) {
                            appState.showIntroNow = false
                            appState.recordUserActivity()
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 1.035)))
                    .zIndex(10)
                }

                if let relBanner = appState.releaseAlertBanner, !relBanner.isEmpty {
                    VStack {
                        Text(relBanner)
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 11)
                            .background(Color(red: 0.07, green: 0.11, blue: 0.17).opacity(0.95))
                            .overlay(Capsule().stroke(AppBrandTheme.accentBright, lineWidth: 1.5))
                            .clipShape(Capsule())
                            .shadow(radius: 12)
                            .padding(.top, 24)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(25)
                    .task(id: relBanner) {
                        try? await Task.sleep(nanoseconds: 5_500_000_000)
                        if appState.releaseAlertBanner == relBanner {
                            withAnimation(.easeOut(duration: 0.25)) { appState.releaseAlertBanner = nil }
                        }
                    }
                }

                // Écran de veille cinéma style Netflix (désactivé sur les profils en Mode TV Freebox)
                if appState.showScreensaverNow && !appState.activeProfileIsTvMode && !appState.isVideoPlayerActive && !appState.showIntroNow {
                    NetflixScreensaverView(
                        onDismiss: {
                            withAnimation(.easeOut(duration: 0.25)) {
                                appState.showScreensaverNow = false
                                appState.recordUserActivity()
                            }
                        },
                        onOpenItem: { item in
                            withAnimation(.easeOut(duration: 0.2)) {
                                appState.showScreensaverNow = false
                                appState.recordUserActivity()
                            }
                            appState.pendingDeepLink = DeepLinkTarget(preview: item, episodeId: nil, autoPlay: false)
                        }
                    )
                    .transition(.opacity)
                    .zIndex(20)
                }
            }
            #if canImport(UIKit)
            .background(ScreensaverActivityMonitor { appState.recordUserActivity() })
            .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.voiceOverStatusDidChangeNotification)) { _ in
                let running = UIAccessibility.isVoiceOverRunning
                appState.isVoiceOverActive = running
                if running {
                    // Rafraîchit immédiatement l'arbre d'accessibilité si VoiceOver est activé en cours d'utilisation !
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        UIAccessibility.post(notification: .screenChanged, argument: nil)
                    }
                }
            }
            #endif
            .animation(.easeInOut(duration: 0.2), value: appState.showProfilePicker)
            .animation(.easeInOut(duration: 0.35), value: appState.showScreensaverNow)
            .task {
                // Vérification d'inactivité précise (horloge monotone toutes les 2 s) hors lecture vidéo et au premier plan uniquement
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard !Task.isCancelled else { break }
                    let delay = appState.screensaverDelaySeconds
                    guard delay > 0,
                          appState.isAppInForeground,
                          !appState.showScreensaverNow,
                          !appState.activeProfileIsTvMode,
                          !appState.isVideoPlayerActive,
                          !appState.showIntroNow,
                          !appState.showProfilePicker,
                          appState.activeProfile != nil else { continue }
                    if ProcessInfo.processInfo.systemUptime - appState.lastUserActivityUptime >= Double(delay) {
                        await MainActor.run {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                appState.showScreensaverNow = true
                            }
                        }
                    }
                }
            }
            .onChange(of: appState.isVideoPlayerActive) { _, active in
                if active {
                    appState.showScreensaverNow = false
                } else {
                    appState.recordUserActivity()
                }
            }
            .onChange(of: appState.showProfilePicker) { _, showing in
                if !showing { appState.recordUserActivity() }
            }
            .onChange(of: appState.screensaverDelaySeconds) { _, newDelay in
                if newDelay <= 0 { appState.showScreensaverNow = false }
                appState.recordUserActivity()
            }
            .tint(AppBrandTheme.accent)
            .preferredColorScheme(.dark)
            .environment(\.locale, Locale(identifier: "fr_FR"))
            .environmentObject(appState)
            .task {
                if !appState.showIntroNow {
                    await runInitialSyncIfNeeded()
                }
            }
            .onChange(of: appState.showIntroNow) { _, showingIntro in
                if !showingIntro {
                    Task { await runInitialSyncIfNeeded() }
                }
            }
            .onChange(of: scenePhase) { _, phase in
                appState.isAppInForeground = (phase == .active)
                if phase == .active {
                    appState.recordUserActivity()
                }
                if phase == .active && !appState.showIntroNow {
                    if appState.autoReadSubtitles {
                        SubtitleVoiceController.warmUpNeuralServer()
                    }
                    Task {
                        await appState.refreshWatchProgressQuick()
                        await appState.refreshTop10FranceIfNewDay()
                        await appState.syncProfileConfigsQuickIfNeeded()
                    }
                }
            }
            .onOpenURL { url in
                let raw = url.absoluteString
                if raw.contains("wp=") || raw.lowercased().hasPrefix("pirateflix://wp/") {
                    let nm = appState.activeProfile?.name ?? "Ami"
                    WatchPartyManager.shared.joinRoom(rawInput: raw, myName: nm)
                } else {
                    appState.handleDeepLink(url)
                }
            }
            .onReceive(WatchPartyManager.shared.$pendingOpenMedia) { media in
                guard let media, appState.activeProfile != nil else { return }
                WatchPartyManager.shared.clearPendingOpenMedia()
                appState.showProfilePicker = false
                appState.showIntroNow = false
                appState.pendingDeepLink = DeepLinkTarget(preview: media.toPreview(), episodeId: media.episodeId, autoPlay: true)
            }
            .fullScreenCover(item: $appState.pendingDeepLink) { target in
                NavigationStack {
                    DetailView(preview: target.preview, autoResumeEpisodeId: target.episodeId, autoPlayOnOpen: target.autoPlay)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Fermer") {
                                    appState.pendingDeepLink = nil
                                }
                            }
                        }
                }
                .environment(\.locale, Locale(identifier: "fr_FR"))
                .environmentObject(appState)
            }
        }
    }

    @MainActor
    private func runInitialSyncIfNeeded() async {
        guard !didRunInitialNuvioSync else { return }
        didRunInitialNuvioSync = true
        if appState.nuvioEmail != nil {
            await appState.syncWithNuvio(pullProfiles: true)
        } else {
            await appState.repairWatchHistoryMetadata(force: false)
        }
    }
}
