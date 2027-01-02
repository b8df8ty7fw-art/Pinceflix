import SwiftUI
#if !os(tvOS)
import UIKit
#endif

struct WatchPartySheetView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var wp = WatchPartyManager.shared
    @Environment(\.dismiss) private var dismiss

    let contextMedia: WatchPartyMedia?
    var isCurrentlyPlaying: Bool = false
    var onStartPlayback: (() -> Void)? = nil

    @State private var joinInput: String = ""
    @State private var joinError: String? = nil
    @State private var chatInput: String = ""
    @State private var copiedNotice: Bool = false

    private var myName: String {
        appState.activeProfile?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? appState.activeProfile!.name
            : "Ami"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if wp.isActive {
                        activeRoomContent
                    } else {
                        idleJoinOrCreateContent
                    }
                }
                .padding(20)
            }
            .background(Color(red: 0.05, green: 0.07, blue: 0.11).ignoresSafeArea())
            .navigationTitle("👥 Watch Party")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private var activeRoomContent: some View {
        let shareUrl = wp.buildShareUrl()
        let qrUrlStr = "https://api.qrserver.com/v1/create-qr-code/?size=200x200&data=\(shareUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"

        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("CODE DE LA SALLE")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(Color(red: 0.58, green: 0.77, blue: 0.99))
                Text(wp.roomCode)
                    .font(.system(size: 30, weight: .black, design: .monospaced))
                    .foregroundStyle(.white)
                Text(wp.statusText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 0.53, green: 0.94, blue: 0.67))
            }
            Spacer()
            if let qUrl = URL(string: qrUrlStr) {
                AsyncImage(url: qUrl) { img in
                    img.resizable().scaledToFit()
                } placeholder: {
                    ProgressView()
                }
                .frame(width: 92, height: 92)
                .padding(5)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
        .background(Color(red: 0.09, green: 0.15, blue: 0.23))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppBrandTheme.accent.opacity(0.55), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))

        Text(shareUrl)
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.72))
            .lineLimit(2)

        #if !os(tvOS)
        HStack(spacing: 10) {
            Button {
                UIPasteboard.general.string = shareUrl
                copiedNotice = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copiedNotice = false }
            } label: {
                Label(copiedNotice ? "Lien copié !" : "Copier le lien", systemImage: copiedNotice ? "checkmark" : "doc.on.doc")
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(AppBrandTheme.accent)

            if let u = URL(string: shareUrl) {
                ShareLink(item: u, subject: Text("Watch Party PirateFlix"), message: Text("Rejoins ma Watch Party PirateFlix (code \(wp.roomCode)) :")) {
                    Label("Partager", systemImage: "square.and.arrow.up")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        #endif

        Text("👥 \(max(1, wp.members.count)) connecté(s) : \(wp.members.map { ($0.isHost ? "👑 " : "") + $0.name }.joined(separator: ", "))")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.88))

        if wp.isHost {
            Toggle("🔒 Contrôle réservé à l'hôte uniquement", isOn: Binding(
                get: { wp.hostOnly },
                set: { wp.setHostOnlyMode($0) }
            ))
            .foregroundStyle(.white)
        }

        HStack(spacing: 8) {
            ForEach(["😂", "🔥", "😱", "❤️", "👏", "🍿"], id: \.self) { em in
                Button {
                    wp.sendReaction(em)
                } label: {
                    Text(em)
                        .font(.title3)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
            }
        }

        VStack(alignment: .leading, spacing: 5) {
            ForEach(wp.chatMessages.suffix(12)) { msg in
                if msg.isSystem {
                    Text(msg.text)
                        .font(.caption2)
                        .italic()
                        .foregroundStyle(.white.opacity(0.62))
                } else {
                    Text("**\(msg.author)** \(msg.text)")
                        .font(.caption)
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .padding(10)
        .background(Color.black.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 10))

        #if !os(tvOS)
        HStack(spacing: 8) {
            TextField("Écrire un message...", text: $chatInput)
                .textFieldStyle(.roundedBorder)
            Button("Envoyer") {
                if !chatInput.isEmpty {
                    wp.sendChat(chatInput)
                    chatInput = ""
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(AppBrandTheme.accent)
        }
        #endif

        HStack(spacing: 10) {
            if !isCurrentlyPlaying, let onStartPlayback {
                Button("▶ Lancer") {
                    dismiss()
                    onStartPlayback()
                }
                .buttonStyle(.borderedProminent)
                .tint(AppBrandTheme.accent)
            }
            Button("🔄 Resynchro") { wp.requestResync() }
                .buttonStyle(.bordered)
            Button("🚪 Quitter", role: .destructive) {
                wp.leaveRoom()
                dismiss()
            }
            .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private var idleJoinOrCreateContent: some View {
        if let media = contextMedia {
            VStack(alignment: .leading, spacing: 10) {
                Text("Créer une Watch Party")
                    .font(.headline.bold())
                    .foregroundStyle(.white)
                Text("Créez un lien instantané pour regarder « \(media.name) » avec vos amis (Web, iPhone, Android, TV).")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))
                Button {
                    wp.createRoom(media: media, myName: myName)
                } label: {
                    Text("✨ Créer la Watch Party & obtenir le lien")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppBrandTheme.accent)
            }
            .padding(14)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }

        VStack(alignment: .leading, spacing: 10) {
            Text("Rejoindre une Watch Party")
                .font(.headline.bold())
                .foregroundStyle(.white)
            Text("Collez le lien partagé par votre ami ou tapez simplement son code à 6 caractères.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.72))
            TextField("Lien PirateFlix ou code (ex. PF4K9M)", text: $joinInput)
                #if !os(tvOS)
                .textFieldStyle(.roundedBorder)
                #endif
                .autocorrectionDisabled()
            if let err = joinError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(Color(red: 0.99, green: 0.65, blue: 0.65))
            }
            Button {
                if wp.joinRoom(rawInput: joinInput, myName: myName) {
                    joinInput = ""
                    joinError = nil
                } else {
                    joinError = "Code ou lien Watch Party invalide."
                }
            } label: {
                Text("🚀 Rejoindre la salle")
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(AppBrandTheme.accent)
        }
        .padding(14)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct PlayerWatchPartySyncOverlay: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var vlc: VLCPlayerController
    @ObservedObject var wp = WatchPartyManager.shared
    let media: WatchPartyMedia
    @Binding var showSheet: Bool
    let onToast: (String) -> Void

    @State private var floatingText: String? = nil

    var body: some View {
        ZStack {
            if wp.isActive {
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            showSheet = true
                        } label: {
                            Text("👥 \(wp.roomCode) • \(max(1, wp.members.count))")
                                .font(.caption.weight(.heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color(red: 0.03, green: 0.06, blue: 0.11).opacity(0.84))
                                .overlay(Capsule().stroke(AppBrandTheme.accent.opacity(0.8), lineWidth: 1))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 14)
                        .padding(.trailing, 18)
                    }
                    Spacer()
                }
            }

            if let txt = floatingText {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(txt)
                            .font(.headline.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.82))
                            .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1))
                            .clipShape(Capsule())
                            .padding(.trailing, 24)
                            .padding(.bottom, 100)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .onChange(of: vlc.isPlaying) { _, playing in
            guard wp.isActive else { return }
            let pos = max(0, vlc.currentTimeSeconds)
            wp.lastKnownHostPosSec = pos
            wp.lastKnownHostPlaying = playing
            wp.sendControl(action: playing ? "play" : "pause", posSec: pos, playing: playing)
        }
        .onChange(of: wp.remoteControl) { _, rc in
            guard let rc, wp.isActive else { return }
            let cur = max(0, vlc.currentTimeSeconds)
            let threshold = rc.forceSeek ? 0.9 : 2.1
            wp.suppressLocalUntil = Date().addingTimeInterval(1.8)
            if abs(cur - rc.positionSec) > threshold {
                vlc.seek(toSeconds: max(0, rc.positionSec))
            }
            if rc.playing != vlc.isPlaying {
                _ = vlc.togglePlayPause()
            }
        }
        .onChange(of: wp.lastToast?.0) { _, _ in
            if let msg = wp.lastToast?.1 { onToast(msg) }
        }
        .onChange(of: wp.floatingReaction?.nonce) { _, _ in
            guard let r = wp.floatingReaction else { return }
            let label = "\(r.emoji) \(r.author)".trimmingCharacters(in: .whitespaces)
            floatingText = label
            Task {
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                if floatingText == label { floatingText = nil }
            }
        }
        .task(id: "\(wp.roomCode):\(media.episodeId ?? "")") {
            guard wp.isActive else { return }
            while !Task.isCancelled && wp.isActive {
                let pos = max(0, vlc.currentTimeSeconds)
                let playing = vlc.isPlaying
                wp.lastKnownHostPosSec = pos
                wp.lastKnownHostPlaying = playing
                wp.sendStateHeartbeat(media: media, posSec: pos, playing: playing)
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
        }
        .sheet(isPresented: $showSheet) {
            WatchPartySheetView(contextMedia: media, isCurrentlyPlaying: true)
                .environmentObject(appState)
        }
    }
}
