import Foundation
#if !os(tvOS)
import UserNotifications
#endif

/// Gestionnaire multi-plateformes des notifications de sorties (épisodes, films & séries suivis).
/// - iOS / iPadOS / macOS : vraies notifications locales système (UNUserNotificationCenter) planifiées à l'heure France + alertes du jour.
/// - tvOS : bandeau élégant intégré dès l'ouverture lorsqu'un épisode/film suivi vient de sortir.
final class ReleaseNotificationManager {
    static let shared = ReleaseNotificationManager()
    private let sentKey = "pf_notified_releases_v1"
    private let parisTz = TimeZone(identifier: "Europe/Paris") ?? .current

    private init() {}

    func requestPermissionIfNeeded() {
        #if !os(tvOS)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        #endif
    }

    /// Vérifie les sorties suivies (Ma liste + Reprendre / Historique) :
    /// 1) Déclenche une notification immédiate (dédupliquée) pour les sorties parues aujourd'hui ou dans les dernières 48h
    /// 2) Planifie les prochaines sorties à venir dans le système iOS/macOS (jusqu'à 40 alertes)
    /// 3) Retourne un résumé court pour affichage en bandeau in-app (idéal sur Apple TV).
    func checkAndSchedule(entries: [CalendarEntry]) -> String? {
        guard !entries.isEmpty else { return nil }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = parisTz

        let todayIso = df.string(from: Date())
        guard let todayDate = df.date(from: todayIso) else { return nil }
        let twoDaysAgo = todayDate.addingTimeInterval(-48 * 3600)

        var sentMap = (UserDefaults.standard.dictionary(forKey: sentKey) as? [String: Double]) ?? [:]
        var sentNowCount = 0
        var firstBanner: String? = nil

        #if !os(tvOS)
        let center = UNUserNotificationCenter.current()
        var scheduledCount = 0
        #endif

        for e in entries where e.isFollowed {
            guard let d = df.date(from: e.dateIso) else { continue }
            let key = "\(e.kind):\(e.preview.id):\(e.episodeCode ?? "0"):\(e.dateIso)"

            let epPart: String = {
                let sub = (e.subtitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let code = (e.episodeCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !sub.isEmpty && !code.isEmpty && !sub.lowercased().hasPrefix(code.lowercased()) {
                    return "\(code) • \(sub)"
                }
                if !sub.isEmpty { return sub }
                if !code.isEmpty { return code }
                return "Sortie officielle disponible"
            }()

            // A) Sortie parue aujourd'hui ou dans les 48 dernières heures -> alerte immédiate (dédupliquée)
            if d >= twoDaysAgo && d <= todayDate {
                if sentMap[key] == nil {
                    sentMap[key] = Date().timeIntervalSince1970
                    let whenTxt = (e.dateIso == todayIso)
                        ? (e.airTime.flatMap { $0.isEmpty ? nil : "Aujourd'hui à \($0)" } ?? "Aujourd'hui")
                        : "Nouvelle sortie"
                    let title = "🎬 \(e.title)"
                    let body = "\(epPart) (\(whenTxt))"
                    if firstBanner == nil { firstBanner = "\(title) • \(body)" }
                    #if !os(tvOS)
                    if sentNowCount < 3 {
                        let content = UNMutableNotificationContent()
                        content.title = title
                        content.body = body
                        content.sound = .default
                        let trig = UNTimeIntervalNotificationTrigger(timeInterval: Double(1 + sentNowCount * 2), repeats: false)
                        let req = UNNotificationRequest(identifier: "pf_now_\(key.hashValue)", content: content, trigger: trig)
                        center.add(req, withCompletionHandler: nil)
                    }
                    #endif
                    sentNowCount += 1
                }
            } else if d > todayDate {
                // B) Sortie future à venir -> planification calendrier exacte (fuseau Europe/Paris) sur iOS/iPadOS/macOS
                #if !os(tvOS)
                if scheduledCount < 40 {
                    var cal = Calendar(identifier: .gregorian)
                    cal.timeZone = parisTz
                    var comps = cal.dateComponents([.year, .month, .day], from: d)
                    if let t = e.airTime, t.contains(":") {
                        let p = t.split(separator: ":")
                        comps.hour = Int(p.first ?? "9") ?? 9
                        comps.minute = Int(p.last ?? "0") ?? 0
                    } else {
                        comps.hour = 9
                        comps.minute = 0
                    }
                    comps.timeZone = parisTz
                    let content = UNMutableNotificationContent()
                    content.title = "🎬 \(e.title)"
                    content.body = "\(epPart) — Disponible aujourd'hui sur PirateFlix"
                    content.sound = .default
                    let trig = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                    let req = UNNotificationRequest(identifier: "pf_sched_\(key.hashValue)", content: content, trigger: trig)
                    center.add(req, withCompletionHandler: nil)
                    scheduledCount += 1
                }
                #endif
            }
        }

        if sentNowCount > 0 {
            if sentMap.count > 200 {
                let sorted = sentMap.sorted { $0.value > $1.value }.prefix(180)
                sentMap = Dictionary(uniqueKeysWithValues: sorted.map { ($0.key, $0.value) })
            }
            UserDefaults.standard.set(sentMap, forKey: sentKey)
        }
        return firstBanner
    }

    func sendTestOrCheck(entries: [CalendarEntry]) -> String {
        requestPermissionIfNeeded()
        if let found = checkAndSchedule(entries: entries) {
            return found
        }
        let msg = "Notifications actives ! Vous serez alerté dès la prochaine sortie de vos films et séries suivis."
        #if !os(tvOS)
        let content = UNMutableNotificationContent()
        content.title = "🔔 PirateFlix — Notifications actives"
        content.body = msg
        content.sound = .default
        let trig = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let req = UNNotificationRequest(identifier: "pf_test_notif", content: content, trigger: trig)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
        #endif
        return "🔔 \(msg)"
    }
}
