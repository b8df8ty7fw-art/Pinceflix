import SwiftUI
import UIKit
#if os(iOS)
import PhotosUI
#endif

/// Utilitaire de recadrage carré + compression JPEG 256×256 pour stocker une photo de médiathèque légère en Base64.
enum ProfilePhotoHelper {
    static func compressToSquareBase64(_ data: Data, maxDimension: CGFloat = 256, quality: CGFloat = 0.82) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        return compressImageToSquareBase64(image, maxDimension: maxDimension, quality: quality)
    }

    static func compressImageToSquareBase64(_ image: UIImage, maxDimension: CGFloat = 256, quality: CGFloat = 0.82) -> String? {
        let origSize = image.size
        guard origSize.width > 0 && origSize.height > 0 else { return nil }
        let side = min(origSize.width, origSize.height)
        let target = min(side, maxDimension)
        let scale = target / side
        let drawWidth = origSize.width * scale
        let drawHeight = origSize.height * scale
        let origin = CGPoint(x: (target - drawWidth) / 2.0, y: (target - drawHeight) / 2.0)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format)
        let square = renderer.image { _ in
            image.draw(in: CGRect(origin: origin, size: CGSize(width: drawWidth, height: drawHeight)))
        }
        guard let jpeg = square.jpegData(compressionQuality: quality) else { return nil }
        return jpeg.base64EncodedString()
    }

    static func decodeBase64Image(_ raw: String?) -> UIImage? {
        guard var str = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty else { return nil }
        if let comma = str.firstIndex(of: ","), str.hasPrefix("data:") {
            str = String(str[str.index(after: comma)...])
        }
        guard let data = Data(base64Encoded: str, options: .ignoreUnknownCharacters) else { return nil }
        return UIImage(data: data)
    }
}

struct ProfileAvatarView: View {
    let colorHex: String
    var avatarImageBase64: String? = nil
    var avatarImageUrl: String? = nil
    let size: CGFloat
    let isEditing: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.12)
                .fill(Color(hex: colorHex))
                .frame(width: size, height: size)

            if let uiImg = ProfilePhotoHelper.decodeBase64Image(avatarImageBase64) {
                Image(uiImage: uiImg)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.12))
            } else if let urlStr = avatarImageUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !urlStr.isEmpty {
                CachedAsyncImage(urlString: urlStr) {
                    defaultSmiley
                }
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.12))
            } else {
                defaultSmiley
            }

            if isEditing {
                RoundedRectangle(cornerRadius: size * 0.12)
                    .fill(Color.black.opacity(0.55))
                    .frame(width: size, height: size)
                Image(systemName: "pencil")
                    .font(.system(size: size * 0.28, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
    }

    private var defaultSmiley: some View {
        // Smiley Netflix-style
        VStack(spacing: size * 0.12) {
            HStack(spacing: size * 0.24) {
                Circle().fill(.white.opacity(0.92)).frame(width: size * 0.11, height: size * 0.11)
                Circle().fill(.white.opacity(0.92)).frame(width: size * 0.11, height: size * 0.11)
            }
            SmileArc()
                .stroke(.white.opacity(0.92), style: StrokeStyle(lineWidth: size * 0.06, lineCap: .round))
                .frame(width: size * 0.44, height: size * 0.18)
        }
    }
}

struct SmileArc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.maxY)
        )
        return path
    }
}

#if os(iOS)
private struct CameraImagePicker: UIViewControllerRepresentable {
    var onPicked: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.allowsEditing = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraImagePicker
        init(parent: CameraImagePicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage) {
                parent.onPicked(img)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
#endif

struct ProfilePickerView: View {
    @EnvironmentObject var appState: AppState
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSizeClass
    #endif

    @State private var isManaging = false
    @State private var showEditor = false
    @State private var editingProfile: AddonProfile?
    @State private var draftName = ""
    @State private var draftURL = ""
    @State private var draftTmdbKey = ""
    @State private var draftColor = "#B91C1C"
    @State private var draftAvatarBase64: String? = nil
    @State private var draftAvatarUrl: String = ""
    @State private var draftSelectedSourceIds: Set<String> = []
    @State private var draftKidsMode: Bool = false
    @State private var draftShowCustomUrl: Bool = false
    @State private var showAdvancedSection: Bool = false
    #if os(iOS)
    @State private var pickedPhotoItem: PhotosPickerItem? = nil
    @State private var showCameraPicker: Bool = false
    #endif
    @State private var showNuvioLogin = false
    @State private var nuvioLoginMode = "qr" // "qr" (prioritaire) | "email"
    @State private var nuvioEmailInput = ""
    @State private var nuvioPasswordInput = ""
    #if os(tvOS)
    @FocusState private var focusedProfileId: UUID?
    #endif

    private let palette = ["#B91C1C", "#1D4ED8", "#15803D", "#B45309", "#7E22CE", "#334155"]

    private var useHorizontalLayout: Bool {
        #if os(tvOS)
        return true
        #else
        return hSizeClass == .regular
        #endif
    }

    private var avatarSize: CGFloat {
        #if os(tvOS)
        return 210
        #else
        return useHorizontalLayout ? 150 : 122
        #endif
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.04, green: 0.04, blue: 0.06).ignoresSafeArea()

                VStack(spacing: 28) {
                    HStack {
                        PirateFlixBrandView(height: 26)
                        Spacer()
                        #if os(iOS)
                        Button(isManaging ? "Terminé" : "Modifier") {
                            isManaging.toggle()
                        }
                        .foregroundStyle(.white)
                        #endif
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 16)

                    Spacer()

                    Text(isManaging ? "Gérer les profils" : "Qui est-ce ?")
                        .font(.largeTitle.bold())
                        .foregroundStyle(.white)

                    if useHorizontalLayout {
                        // iPad & Apple TV : rangée horizontale centrée avec focus immédiat sur le DERNIER profil sélectionné !
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 32) {
                                    profileTiles
                                }
                                .padding(.horizontal, 40)
                                .padding(.vertical, 16)
                            }
                            #if os(tvOS)
                            .focusSection()
                            #endif
                            .onAppear {
                                focusLastActiveProfile(scrollProxy: proxy)
                            }
                            .onChange(of: appState.showProfilePicker) { _, shown in
                                if shown { focusLastActiveProfile(scrollProxy: proxy) }
                            }
                        }
                    } else {
                        // iPhone : grille 2 colonnes centrée
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.fixed(avatarSize + 12)), GridItem(.fixed(avatarSize + 12))], spacing: 26) {
                                profileTiles
                            }
                            .padding(.vertical, 12)
                        }
                    }

                    HStack(spacing: 20) {
                        if !appState.profiles.isEmpty {
                            Button {
                                isManaging.toggle()
                                #if os(tvOS)
                                if let targetId = appState.activeProfileId ?? appState.profiles.first?.id {
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                        focusedProfileId = targetId
                                    }
                                }
                                #endif
                            } label: {
                                Text(isManaging ? "Terminé" : "Gérer les profils")
                                    .font(.headline.bold())
                            }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: isManaging, horizontalPadding: 24, verticalPadding: 13))
                        }

                        Button {
                            showNuvioLogin = true
                        } label: {
                            Label(
                                appState.nuvioEmail != nil ? "Synchro Nuvio active" : "Connexion Nuvio (QR Code)",
                                systemImage: appState.nuvioEmail != nil ? "checkmark.icloud.fill" : "qrcode"
                            )
                            .font(.headline.bold())
                        }
                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: true, accentColor: appState.nuvioEmail != nil ? .green : AppBrandTheme.accent, horizontalPadding: 24, verticalPadding: 13))
                    }
                    #if os(tvOS)
                    .focusSection()
                    #endif

                    Spacer()
                }
            }
            .sheet(isPresented: $showEditor) {
                let sources = appState.availableCatalogSources()
                let chosenSources = sources.filter { draftSelectedSourceIds.contains($0.id) }
                let hasStreamingSelected = chosenSources.contains { !$0.isTvSource }
                let hasTvOnlySelected = !chosenSources.isEmpty && chosenSources.allSatisfy(\.isTvSource)
                let canSave = !chosenSources.isEmpty || (editingProfile != nil)

                NavigationStack {
                    Form {
                        Section("Identité & Photo") {
                            HStack(spacing: 16) {
                                ProfileAvatarView(
                                    colorHex: draftColor,
                                    avatarImageBase64: draftAvatarBase64,
                                    avatarImageUrl: draftAvatarUrl.isEmpty ? nil : draftAvatarUrl,
                                    size: 84,
                                    isEditing: false
                                )
                                VStack(alignment: .leading, spacing: 10) {
                                    #if os(iOS)
                                    PhotosPicker(selection: $pickedPhotoItem, matching: .images, photoLibrary: .shared()) {
                                        Label("Photothèque", systemImage: "photo.on.rectangle.angled")
                                            .font(.subheadline.bold())
                                    }
                                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                        Button {
                                            showCameraPicker = true
                                        } label: {
                                            Label("Prendre une photo", systemImage: "camera.fill")
                                                .font(.subheadline.bold())
                                        }
                                    }
                                    #endif
                                    if draftAvatarBase64 != nil || !draftAvatarUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        Button("Retirer la photo", role: .destructive) {
                                            draftAvatarBase64 = nil
                                            draftAvatarUrl = ""
                                        }
                                        .font(.caption.bold())
                                    } else {
                                        Text("Personnalisez votre profil.")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 4)

                            TextField("Nom du profil (ex. Yanis, Salon, Enfant, TV...)", text: $draftName)

                            HStack(spacing: 12) {
                                Text("Couleur")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                ForEach(palette, id: \.self) { hex in
                                    Button {
                                        draftColor = hex
                                    } label: {
                                        Circle()
                                            .fill(Color(hex: hex))
                                            .frame(width: 30, height: 30)
                                            .overlay(
                                                Circle().stroke(.white, lineWidth: draftColor == hex ? 3 : 0)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        if hasStreamingSelected && !hasTvOnlySelected {
                            Section("Mode d'affichage") {
                                Toggle(isOn: $draftKidsMode) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Mode Enfant (Jeunesse filtrée)").font(.subheadline.bold())
                                        Text("N'affiche que les dessins animés et contenus jeunesse adaptés.").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }

                        if sources.isEmpty {
                            Section("Connexion Nuvio requise") {
                                Text("Connectez votre compte Nuvio par QR Code ou e-mail pour activer automatiquement vos catalogues.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Button("Connecter mon compte Nuvio") {
                                    showEditor = false
                                    showNuvioLogin = true
                                }
                            }
                        }

                        Section {
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showAdvancedSection.toggle()
                                }
                            } label: {
                                HStack {
                                    Label("Options avancées (URL photo, Catalogues, Clé TMDB)", systemImage: "slider.horizontal.3")
                                        .font(.subheadline.bold())
                                    Spacer()
                                    Image(systemName: showAdvancedSection ? "chevron.up" : "chevron.down")
                                        .font(.caption.bold())
                                        .foregroundStyle(.secondary)
                                }
                            }

                            if showAdvancedSection {
                                TextField("Lien URL d'une photo (optionnel)", text: $draftAvatarUrl)
                                    #if os(iOS)
                                    .keyboardType(.URL)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    #endif
                                    .onChange(of: draftAvatarUrl) { _, newVal in
                                        if !newVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                            draftAvatarBase64 = nil
                                        }
                                    }

                                if !sources.isEmpty {
                                    ForEach(sources) { src in
                                        Toggle(isOn: Binding(
                                            get: { draftSelectedSourceIds.contains(src.id) },
                                            set: { on in
                                                if on { draftSelectedSourceIds.insert(src.id) }
                                                else { draftSelectedSourceIds.remove(src.id) }
                                            }
                                        )) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(src.label).font(.subheadline.bold())
                                                Text(src.subtitle).font(.caption).foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                }

                                TextField("Clé API TMDB isolée à ce profil (optionnel)", text: $draftTmdbKey)
                                    #if os(iOS)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    #endif
                            }
                        }

                        Section {
                            Button(editingProfile == nil ? "Créer le profil" : "Enregistrer") {
                                let primarySrc = chosenSources.first(where: { !$0.isTvSource }) ?? chosenSources.first
                                let finalUrl = primarySrc?.manifestURL ?? editingProfile?.manifestURL ?? ""
                                var extras: [String] = []
                                for s in chosenSources {
                                    if !extras.contains(s.manifestURL) { extras.append(s.manifestURL) }
                                    for ex in s.extraURLs where !extras.contains(ex) { extras.append(ex) }
                                }
                                extras.removeAll { $0 == finalUrl }
                                let tvFlag = hasTvOnlySelected
                                let kidsFlag = tvFlag ? false : draftKidsMode

                                if let existing = editingProfile {
                                    appState.updateProfile(
                                        existing,
                                        name: draftName,
                                        manifestURL: finalUrl,
                                        colorHex: draftColor,
                                        tmdbApiKey: draftTmdbKey,
                                        avatarImageBase64: draftAvatarBase64,
                                        avatarImageUrl: draftAvatarUrl,
                                        updateAvatar: true,
                                        extraManifestURLs: extras,
                                        isTvMode: tvFlag,
                                        isKidsMode: kidsFlag
                                    )
                                    if appState.activeProfileId == existing.id {
                                        Task { await appState.refreshHome() }
                                    }
                                } else {
                                    let fallbackName = tvFlag ? "TV" : (kidsFlag ? "Enfant" : "Profil \(appState.profiles.count + 1)")
                                    let finalName = draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallbackName : draftName
                                    Task {
                                        await appState.addProfile(
                                            name: finalName,
                                            manifestURL: finalUrl,
                                            colorHex: draftColor,
                                            tmdbApiKey: draftTmdbKey,
                                            avatarImageBase64: draftAvatarBase64,
                                            avatarImageUrl: draftAvatarUrl,
                                            extraManifestURLs: extras,
                                            isTvMode: tvFlag,
                                            isKidsMode: kidsFlag
                                        )
                                    }
                                }
                                showEditor = false
                            }
                            .disabled(!canSave)

                            if let existing = editingProfile {
                                Button("Supprimer ce profil", role: .destructive) {
                                    appState.deleteProfile(existing)
                                    showEditor = false
                                }
                            }
                        }
                    }
                    #if os(iOS)
                    .fullScreenCover(isPresented: $showCameraPicker) {
                        CameraImagePicker { img in
                            if let b64 = ProfilePhotoHelper.compressImageToSquareBase64(img) {
                                draftAvatarBase64 = b64
                                draftAvatarUrl = ""
                            }
                        }
                        .ignoresSafeArea()
                    }
                    .onChange(of: pickedPhotoItem) { _, newItem in
                        guard let newItem else { return }
                        Task {
                            if let data = try? await newItem.loadTransferable(type: Data.self),
                               let b64 = ProfilePhotoHelper.compressToSquareBase64(data) {
                                await MainActor.run {
                                    draftAvatarBase64 = b64
                                    draftAvatarUrl = ""
                                    pickedPhotoItem = nil
                                }
                            }
                        }
                    }
                    #endif
                    .navigationTitle(editingProfile == nil ? "Ajouter un profil" : "Modifier le profil")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Annuler") { showEditor = false }
                        }
                    }
                }
            }
            .sheet(isPresented: $showNuvioLogin, onDismiss: {
                appState.cancelNuvioQRLogin()
            }) {
                NavigationStack {
                    Form {
                        if let email = appState.nuvioEmail {
                            Section("Compte Nuvio connecté") {
                                Label("Connecté : \(email)", systemImage: "checkmark.icloud.fill")
                                    .foregroundStyle(.green)
                                if !appState.nuvioSyncStatus.isEmpty {
                                    Text(appState.nuvioSyncStatus)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Button("Synchroniser profils & historique maintenant") {
                                    Task {
                                        await appState.syncWithNuvio(pullProfiles: true)
                                        showNuvioLogin = false
                                    }
                                }
                                Button("Déconnecter", role: .destructive) {
                                    appState.signOutNuvio()
                                }
                            }
                        } else {
                            Section("Méthode de connexion Nuvio") {
                                #if os(tvOS)
                                HStack(spacing: 12) {
                                    Button {
                                        nuvioLoginMode = "qr"
                                        if appState.nuvioQRSession == nil { appState.startNuvioQRLogin() }
                                    } label: {
                                        Label("QR Code (Prioritaire)", systemImage: "qrcode")
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: nuvioLoginMode == "qr", horizontalPadding: 16, verticalPadding: 10))

                                    Button {
                                        nuvioLoginMode = "email"
                                        appState.cancelNuvioQRLogin()
                                    } label: {
                                        Label("E-mail & mot de passe", systemImage: "envelope.fill")
                                    }
                                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: nuvioLoginMode == "email", horizontalPadding: 16, verticalPadding: 10))
                                }
                                #else
                                Picker("Méthode de connexion", selection: $nuvioLoginMode) {
                                    Text("QR Code (Recommandé)").tag("qr")
                                    Text("E-mail & mot de passe").tag("email")
                                }
                                .pickerStyle(.segmented)
                                .onChange(of: nuvioLoginMode) { _, newMode in
                                    if newMode == "qr" {
                                        if appState.nuvioQRSession == nil { appState.startNuvioQRLogin() }
                                    } else {
                                        appState.cancelNuvioQRLogin()
                                    }
                                }
                                #endif
                            }

                            if nuvioLoginMode == "qr" {
                                Section("Connexion rapide par QR Code (Recommandé)") {
                                    if let qr = appState.nuvioQRSession {
                                        VStack(spacing: 14) {
                                            if let uiImg = NuvioQRCodeGenerator.image(for: qr.verificationURIComplete) {
                                                Image(uiImage: uiImg)
                                                    .interpolation(.none)
                                                    .resizable()
                                                    .scaledToFit()
                                                    .frame(width: 210, height: 210)
                                                    .padding(14)
                                                    .background(Color.white)
                                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                                    .accessibilityLabel("QR code de connexion Nuvio. Allez sur \(qr.verificationURI) avec le code \(qr.userCode)")
                                            }
                                            Text(qr.userCode)
                                                .font(.system(size: 32, weight: .black, design: .monospaced))
                                                .kerning(4)
                                                .foregroundStyle(.white)
                                            #if !os(tvOS)
                                            if let directUrl = URL(string: qr.verificationURIComplete) {
                                                Link(destination: directUrl) {
                                                    Label("Ouvrir nuvio.tv/link sur cet appareil", systemImage: "safari.fill")
                                                        .font(.subheadline.bold())
                                                        .frame(maxWidth: .infinity)
                                                }
                                                .buttonStyle(.borderedProminent)
                                                .tint(AppBrandTheme.accent)
                                            }
                                            #endif
                                            Text("Scannez ce QR code ou ouvrez \(qr.verificationURI)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .multilineTextAlignment(.center)
                                            HStack(spacing: 8) {
                                                ProgressView()
                                                Text("En attente d'autorisation sur le site Nuvio...")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)

                                        Button("Générer un nouveau QR Code") {
                                            appState.startNuvioQRLogin()
                                        }
                                    } else {
                                        if !appState.nuvioQRStatus.isEmpty {
                                            Text(appState.nuvioQRStatus)
                                                .font(.caption)
                                                .foregroundStyle(.orange)
                                        }
                                        Button {
                                            appState.startNuvioQRLogin()
                                        } label: {
                                            Label("Afficher le QR Code Nuvio", systemImage: "qrcode")
                                        }
                                    }
                                    Button {
                                        nuvioLoginMode = "email"
                                        appState.cancelNuvioQRLogin()
                                    } label: {
                                        Label("Préférer e-mail et mot de passe", systemImage: "envelope")
                                    }
                                }
                            } else {
                                Section("Connexion par e-mail et mot de passe Nuvio") {
                                    TextField("Adresse e-mail Nuvio", text: $nuvioEmailInput)
                                        #if os(iOS)
                                        .keyboardType(.emailAddress)
                                        .textContentType(.emailAddress)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        #endif
                                    SecureField("Mot de passe Nuvio", text: $nuvioPasswordInput)
                                        #if os(iOS)
                                        .textContentType(.password)
                                        #endif
                                    if !appState.nuvioSyncStatus.isEmpty {
                                        Text(appState.nuvioSyncStatus)
                                            .font(.caption)
                                            .foregroundStyle(.orange)
                                    }
                                    Button(appState.isSyncingNuvio ? "Connexion..." : "Se connecter et importer") {
                                        let e = nuvioEmailInput
                                        let p = nuvioPasswordInput
                                        nuvioPasswordInput = ""
                                        Task {
                                            await appState.signInNuvio(email: e, password: p)
                                            if appState.nuvioEmail != nil {
                                                showNuvioLogin = false
                                            }
                                        }
                                    }
                                    .disabled(appState.isSyncingNuvio || nuvioEmailInput.trimmingCharacters(in: .whitespaces).isEmpty || nuvioPasswordInput.isEmpty)

                                    Button {
                                        nuvioLoginMode = "qr"
                                        appState.startNuvioQRLogin()
                                    } label: {
                                        Label("Revenir au QR Code Nuvio", systemImage: "qrcode")
                                    }
                                }
                            }
                        }
                    }
                    .navigationTitle("Compte Nuvio")
                    .onAppear {
                        if appState.nuvioEmail == nil && nuvioLoginMode == "qr" && appState.nuvioQRSession == nil {
                            appState.startNuvioQRLogin()
                        }
                    }
                    .onChange(of: appState.nuvioEmail) { _, newEmail in
                        if newEmail != nil {
                            showNuvioLogin = false
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Fermer") {
                                appState.cancelNuvioQRLogin()
                                showNuvioLogin = false
                            }
                        }
                    }
                }
            }
        }
    }

    private func focusLastActiveProfile(scrollProxy: ScrollViewProxy) {
        let targetId = appState.activeProfileId ?? appState.profiles.first?.id
        guard let targetId else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            withAnimation(.easeOut(duration: 0.18)) {
                scrollProxy.scrollTo(targetId, anchor: .center)
            }
            #if os(tvOS)
            focusedProfileId = targetId
            #endif
        }
    }

    private func openCreateProfileEditor() {
        let sources = appState.availableCatalogSources()
        editingProfile = nil
        draftName = ""
        draftURL = ""
        draftTmdbKey = ""
        draftColor = palette[appState.profiles.count % palette.count]
        draftAvatarBase64 = nil
        draftAvatarUrl = ""
        draftKidsMode = false
        if let defSrc = sources.first(where: { !$0.isTvSource }) ?? sources.first {
            draftSelectedSourceIds = [defSrc.id]
        } else {
            draftSelectedSourceIds = []
        }
        draftShowCustomUrl = sources.isEmpty
        showAdvancedSection = false
        showEditor = true
    }

    private func openEditProfileEditor(_ profile: AddonProfile) {
        let sources = appState.availableCatalogSources()
        editingProfile = profile
        draftName = profile.name
        draftURL = ""
        draftTmdbKey = profile.tmdbApiKey ?? ""
        draftColor = profile.colorHex ?? "#B91C1C"
        draftAvatarBase64 = profile.avatarImageBase64
        draftAvatarUrl = profile.avatarImageUrl ?? ""
        draftKidsMode = appState.isProfileKidsMode(profile)
        let isTv = appState.isProfileTvMode(profile)
        let profUrls = Set(([profile.manifestURL] + (profile.extraManifestURLs ?? [])).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        let matched = Set(sources.filter { src in
            isTv ? src.isTvSource : (!src.isTvSource && profUrls.contains(src.manifestURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()))
        }.map(\.id))
        if !matched.isEmpty {
            draftSelectedSourceIds = matched
        } else if let fb = sources.first(where: { $0.isTvSource == isTv }) {
            draftSelectedSourceIds = [fb.id]
        } else {
            draftSelectedSourceIds = []
        }
        draftShowCustomUrl = sources.isEmpty
        showAdvancedSection = false
        showEditor = true
    }

    @ViewBuilder
    private var profileTiles: some View {
        ForEach(appState.profiles) { profile in
            let isLastActive = (profile.id == appState.activeProfileId)
            Button {
                if isManaging {
                    openEditProfileEditor(profile)
                } else {
                    Task { await appState.selectProfile(profile) }
                }
            } label: {
                VStack(spacing: 10) {
                    ZStack(alignment: .topTrailing) {
                        ProfileAvatarView(
                            colorHex: profile.colorHex ?? "#B91C1C",
                            avatarImageBase64: profile.avatarImageBase64,
                            avatarImageUrl: profile.avatarImageUrl,
                            size: avatarSize,
                            isEditing: isManaging
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: avatarSize * 0.12)
                                .stroke(isLastActive ? AppBrandTheme.accent : Color.clear, lineWidth: 3)
                        )
                        VStack(alignment: .trailing, spacing: 4) {
                            if appState.isProfileTvMode(profile) {
                                Text("TV")
                                    .font(.caption2.weight(.black))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(AppBrandTheme.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            if appState.isProfileKidsMode(profile) {
                                Text("ENFANT")
                                    .font(.caption2.weight(.black))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.green)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        .padding(8)
                    }
                    Text(profile.name)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
            }
            .id(profile.id)
            #if os(tvOS)
            .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 20))
            .focused($focusedProfileId, equals: profile.id)
            #else
            .buttonStyle(.plain)
            #endif
            .accessibilityLabel(isManaging ? "Modifier le profil \(profile.name)" : "Ouvrir le profil \(profile.name)")
        }

        // Tuile « + Ajouter » toujours accessible à droite des profils (création illimitée avec choix des catalogues)
        Button {
            openCreateProfileEditor()
        } label: {
            VStack(spacing: 10) {
                RoundedRectangle(cornerRadius: avatarSize * 0.12)
                    .strokeBorder(Color.gray.opacity(0.65), style: StrokeStyle(lineWidth: 2, dash: [8]))
                    .frame(width: avatarSize, height: avatarSize)
                    .overlay(
                        Image(systemName: "plus")
                            .font(.system(size: avatarSize * 0.32, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                    )
                Text("Ajouter")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        #if os(tvOS)
        .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: avatarSize * 0.12))
        #else
        .buttonStyle(.plain)
        #endif
        .accessibilityLabel("Ajouter un nouveau profil")
    }
}

extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
