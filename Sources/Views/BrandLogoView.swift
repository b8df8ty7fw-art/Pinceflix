import SwiftUI
import UIKit

/// Cache statique d'images locales pré-décodées hors du thread UI :
/// zéro lecture disque répétée lors des animations de l'intro ou des re-rendus SwiftUI.
enum ImageAssetCache {
    static let clawImage: UIImage? = {
        guard let url = Bundle.main.url(forResource: "pince-claw", withExtension: "png"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        return img.preparingForDisplay() ?? img
    }()

    static let bannerImage: UIImage? = {
        guard let url = Bundle.main.url(forResource: "pinceflix-logo", withExtension: "jpg"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        return img.preparingForDisplay() ?? img
    }()
}

/// Cache mémoire haute performance (150 images / 80 Mo) + décodage asynchrone hors MainActor
/// pour un défilement 60 ips ultra-fluide sur Apple TV 4K sans clignotement d'affiches.
final class PosterImageCache {
    static let shared = PosterImageCache()
    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 180
        c.totalCostLimit = 90 * 1024 * 1024
        return c
    }()
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 25
        return URLSession(configuration: cfg)
    }()

    func image(for urlString: String) -> UIImage? {
        cache.object(forKey: urlString as NSString)
    }

    func load(urlString: String) async -> UIImage? {
        let clean = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let url = URL(string: clean) else { return nil }
        if let hit = cache.object(forKey: clean as NSString) {
            return hit
        }
        guard let (data, resp) = try? await session.data(from: url),
              !Task.isCancelled,
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let raw = UIImage(data: data) else {
            return nil
        }
        if Task.isCancelled { return nil }
        let decoded = await raw.byPreparingForDisplay() ?? raw
        let cost = Int(decoded.size.width * decoded.size.height * decoded.scale * decoded.scale * 4)
        cache.setObject(decoded, forKey: clean as NSString, cost: max(1, cost))
        return decoded
    }
}

struct CachedAsyncImage<Placeholder: View>: View {
    let urlString: String?
    var contentMode: ContentMode = .fill
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var loadedImage: UIImage?
    @State private var loadedURL: String = ""

    var body: some View {
        let clean = urlString?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let immediate = (!clean.isEmpty ? PosterImageCache.shared.image(for: clean) : nil)
            ?? (loadedURL == clean ? loadedImage : nil)

        Group {
            if let uiImg = immediate {
                Image(uiImage: uiImg)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: clean) {
            guard !clean.isEmpty else {
                loadedImage = nil
                loadedURL = ""
                return
            }
            if let hit = PosterImageCache.shared.image(for: clean) {
                loadedImage = hit
                loadedURL = clean
                return
            }
            if let fetched = await PosterImageCache.shared.load(urlString: clean), !Task.isCancelled {
                loadedImage = fetched
                loadedURL = clean
            }
        }
    }
}

struct PinceflixBrandView: View {
    var height: CGFloat = 28

    var body: some View {
        HStack(alignment: .center, spacing: 1) {
            if let uiImg = ImageAssetCache.clawImage {
                Image(uiImage: uiImg)
                    .resizable()
                    .scaledToFit()
                    .frame(height: height * 1.15)
            } else {
                Text("P")
                    .font(.system(size: height, weight: .black))
                    .foregroundStyle(Color(red: 0.90, green: 0.04, blue: 0.08))
            }
            Text("INCEFLIX")
                .font(.system(size: height * 0.92, weight: .black))
                .tracking(1.5)
                .foregroundStyle(Color(red: 0.90, green: 0.04, blue: 0.08))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("PINCEFLIX")
    }
}

/// Bouton profil persistant en haut à droite (Apple TV, iPhone, iPad, Mac) :
/// affiche l'avatar du profil actif et ouvre instantanément « Qui est-ce ? » sans passer par les réglages.
struct TopBarProfileButton: View {
    @EnvironmentObject var appState: AppState
    var compact: Bool = false

    private var avatarSize: CGFloat {
        #if os(tvOS)
        return 38
        #else
        return compact ? 30 : 32
        #endif
    }

    var body: some View {
        if let prof = appState.activeProfile {
            Button {
                appState.showProfilePicker = true
            } label: {
                HStack(spacing: 9) {
                    ProfileAvatarView(
                        colorHex: prof.colorHex ?? "#B91C1C",
                        avatarImageBase64: prof.avatarImageBase64,
                        avatarImageUrl: prof.avatarImageUrl,
                        size: avatarSize,
                        isEditing: false
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: avatarSize * 0.14)
                            .stroke(Color.white.opacity(0.35), lineWidth: 1.2)
                    )
                    if !compact {
                        Text(prof.name)
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .buttonStyle(PinceflixFocusProfileChipStyle())
            .accessibilityLabel("Profil actif : \(prof.name). Changer de profil")
        }
    }
}
