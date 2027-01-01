import Foundation

struct RemoteVersionInfo: Codable {
    let version: String
    let build: Int?
    let notes: String?
    let iosIpaUrl: String?
    let tvosIpaUrl: String?
    let webAppUrl: String?
}

@MainActor
final class UpdateService: ObservableObject {
    @Published var isChecking = false
    @Published var latestInfo: RemoteVersionInfo?
    @Published var statusText: String = ""

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.4.0"
    }

    var isUpdateAvailable: Bool {
        guard let latest = latestInfo?.version else { return false }
        return latest.compare(currentVersion, options: .numeric) == .orderedDescending
    }

    var downloadURL: URL? {
        #if os(tvOS)
        let str = latestInfo?.tvosIpaUrl
        #else
        let str = latestInfo?.iosIpaUrl
        #endif
        return str.flatMap(URL.init(string:))
    }

    func check() async {
        isChecking = true
        statusText = "Vérification de la dernière version..."
        defer { isChecking = false }

        let urlStr = "https://b8df8ty7fw-art.github.io/PirateFlix/version.json?ts=\(Int(Date().timeIntervalSince1970))"
        guard let url = URL(string: urlStr) else { return }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let info = try JSONDecoder().decode(RemoteVersionInfo.self, from: data)
            latestInfo = info
            if isUpdateAvailable {
                statusText = "Nouvelle version v\(info.version) disponible ! \(info.notes ?? "")"
            } else {
                statusText = "Votre application est à jour (v\(currentVersion))."
            }
        } catch {
            statusText = "Version installée : v\(currentVersion) (vérification impossible hors-ligne)."
        }
    }
}
