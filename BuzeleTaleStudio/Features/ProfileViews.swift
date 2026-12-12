import PhotosUI
import SwiftUI

// MARK: - Edit

/// Cont → Editează profilul: photo, name, bio, city, links and the pinned song fans see first.
struct EditProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(StudioSession.self) private var session
    @State private var draft = ArtistProfile()
    @State private var photo: UIImage?
    @State private var pick: PhotosPickerItem?
    @State private var loaded = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case name, bio, city, link(UUID) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Anulează") { dismiss() }
                    .font(ST.font(16, .bold)).foregroundStyle(ST.muted)
                Spacer()
                Text("Profil public").font(ST.font(17, .black)).foregroundStyle(ST.text)
                Spacer()
                Button("Salvează") {
                    session.profile = draft
                    session.profilePhoto = photo
                    dismiss()
                }
                .font(ST.font(16, .black)).foregroundStyle(canSave ? ST.cyan : ST.dim)
                .disabled(!canSave)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, ST.gutter)
            .padding(.vertical, 16)

            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    photoSection
                    field("Nume de artist", text: $draft.displayName, .name)
                    bioField
                    field("Oraș", text: $draft.city, .city)
                    linksSection
                    pinnedSection
                }
                .padding(.horizontal, ST.gutter)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: focus) { _, f in
                guard case .link(let id) = f else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(350))   // after the keyboard is up
                    withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) }
                }
            }
            }
        }
        .background(ST.stage.ignoresSafeArea())
        .presentationBackground(ST.stage)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            draft = session.profile
            photo = session.profilePhoto
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    photo = img.squared(800)
                }
                pick = nil
            }
        }
    }

    private var canSave: Bool { !draft.displayName.trimmingCharacters(in: .whitespaces).isEmpty }

    private var shownPhoto: UIImage? { photo ?? LicensedMedia.image("artist-motans") }

    private var photoSection: some View {
        HStack(spacing: 18) {
            Group {
                if let img = shownPhoto {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [ST.pink, Color(hex: "#6A0026")], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .frame(width: 96, height: 96)
            .clipShape(Circle())
            .overlay(Circle().stroke(ST.cyan, lineWidth: 2).padding(-4))

            VStack(alignment: .leading, spacing: 10) {
                PhotosPicker(selection: $pick, matching: .images) {
                    Label("Schimbă poza", systemImage: "photo.on.rectangle")
                        .font(ST.font(15, .black)).foregroundStyle(.black)
                        .padding(.horizontal, 16).frame(height: 40)
                        .background(Capsule().fill(ST.cyan))
                }
                if photo != nil {
                    Button("Folosește poza casei de discuri") { photo = nil }
                        .font(ST.font(13, .bold)).foregroundStyle(ST.muted)
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 4)
    }

    private var bioField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                label("Despre tine")
                Spacer()
                Text("\(draft.bio.count)/\(ArtistProfile.bioLimit)")
                    .font(ST.font(12, .bold))
                    .foregroundStyle(draft.bio.count > ArtistProfile.bioLimit - 20 ? ST.gold : ST.dim)
            }
            TextEditor(text: $draft.bio)
                .focused($focus, equals: .bio)
                .font(ST.font(16, .semibold))
                .foregroundStyle(ST.text)
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(height: 110)
                .background(box(.bio))
                .onChange(of: draft.bio) { _, v in
                    if v.count > ArtistProfile.bioLimit { draft.bio = String(v.prefix(ArtistProfile.bioLimit)) }
                }
        }
    }

    private var pinnedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            label("Piesa fixată")
            Text("Prima piesă pe care o văd fanii pe pagina ta.")
                .font(ST.font(13, .semibold)).foregroundStyle(ST.muted)
            Menu {
                Button("Niciuna") { draft.pinnedSongId = nil }
                ForEach(Catalog.allSongs) { s in
                    Button(s.title) { draft.pinnedSongId = s.id }
                }
            } label: {
                HStack(spacing: 12) {
                    if let s = draft.pinnedSongId.flatMap(Catalog.song) {
                        CoverArt(release: Catalog.release(s.releaseId), size: 44, radius: 10)
                        Text(s.title).font(ST.font(16, .heavy)).foregroundStyle(ST.text)
                    } else {
                        Text("Nicio piesă fixată").font(ST.font(16, .heavy)).foregroundStyle(ST.dim)
                    }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(ST.dim)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ST.surface))
            }
        }
    }

    private func label(_ s: String) -> some View {
        Text(s.uppercased()).font(ST.font(12, .black)).tracking(1.5).foregroundStyle(ST.muted)
    }

    private func box(_ f: Field) -> some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ST.surface)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(focus == f ? ST.cyan : ST.line, lineWidth: 1))
    }

    private func field(_ title: String, text: Binding<String>, _ f: Field) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            label(title)
            TextField(title, text: text)
                .focused($focus, equals: f)
                .font(ST.font(17, .heavy)).foregroundStyle(ST.text)
                .padding(.horizontal, 14).frame(height: 50)
                .background(box(f))
        }
    }

    // MARK: Links

    private var linksSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                label("Linkuri și rețele")
                Spacer()
                Text("\(draft.links.count)/\(ArtistProfile.maxLinks)")
                    .font(ST.font(12, .bold)).foregroundStyle(ST.dim)
            }
            ForEach($draft.links) { $link in
                linkRow($link)
            }
            if draft.links.count < ArtistProfile.maxLinks {
                Menu {
                    ForEach(SocialPlatform.allCases) { p in
                        Button { add(p) } label: { Label(p.title, systemImage: p.icon) }
                    }
                } label: {
                    Label("Adaugă link", systemImage: "plus")
                        .font(ST.font(15, .black)).foregroundStyle(ST.cyan)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(ST.cyan.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                }
            }
        }
    }

    private func add(_ p: SocialPlatform) {
        let link = SocialLink(platform: p, value: "")
        withAnimation(.snappy) { draft.links.append(link) }
        focus = .link(link.id)
    }

    private func linkRow(_ link: Binding<SocialLink>) -> some View {
        let id = link.wrappedValue.id
        return HStack(spacing: 10) {
            Menu {
                ForEach(SocialPlatform.allCases) { p in
                    Button { link.wrappedValue.platform = p } label: { Label(p.title, systemImage: p.icon) }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: link.wrappedValue.platform.icon)
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(ST.cyan).frame(width: 22)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .black)).foregroundStyle(ST.dim)
                }
                .frame(height: 50)
            }
            .accessibilityLabel("Rețea: \(link.wrappedValue.platform.title)")
            VStack(alignment: .leading, spacing: 1) {
                Text(link.wrappedValue.platform.title).font(ST.font(11, .black)).foregroundStyle(ST.muted)
                TextField(link.wrappedValue.platform.title, text: link.value,
                          prompt: Text(link.wrappedValue.platform.placeholder).foregroundStyle(ST.dim))
                    .focused($focus, equals: .link(id))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(ST.font(16, .semibold)).foregroundStyle(ST.text)
            }
            Button {
                withAnimation(.snappy) { draft.links.removeAll { $0.id == id } }
            } label: {
                Image(systemName: "minus.circle.fill").font(.system(size: 20)).foregroundStyle(ST.dim)
                    .frame(width: 36, height: 50)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Șterge linkul \(link.wrappedValue.platform.title)")
        }
        .padding(.leading, 14).padding(.trailing, 4)
        .frame(minHeight: 58)
        .background(box(.link(id)))
        .id(id)
    }
}

// MARK: - Fan view

/// Preview of the artist page as fans see it in BuzeleTale.
struct PublicProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(StudioSession.self) private var session

    var body: some View {
        let p = session.profile
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero(p)
                VStack(alignment: .leading, spacing: 22) {
                    if !p.bio.isEmpty {
                        Text(p.bio).font(ST.font(16, .semibold)).foregroundStyle(ST.text.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !p.visibleLinks.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(p.visibleLinks) { l in
                                    Label(l.value, systemImage: l.platform.icon)
                                        .font(ST.font(13, .bold)).foregroundStyle(ST.text)
                                        .padding(.horizontal, 12).frame(height: 34)
                                        .background(Capsule().fill(ST.surfaceHigh))
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                    stats
                    if let s = p.pinnedSongId.flatMap(Catalog.song) { pinned(s) }
                    popular
                    Text("Previzualizare: așa arată pagina ta în aplicația BuzeleTale.")
                        .font(ST.font(12, .semibold)).foregroundStyle(ST.dim)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, ST.gutter)
                .padding(.top, 18)
                .padding(.bottom, 40)
            }
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .background(ST.stage.ignoresSafeArea())
        .presentationBackground(ST.stage)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .black)).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(Circle().fill(.black.opacity(0.55)))
            }
            .buttonStyle(.plain)
            .padding(16)
            .accessibilityLabel("Închide")
        }
    }

    private func hero(_ p: ArtistProfile) -> some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let img = session.artistPhoto {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [ST.pink, .black], startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(height: 360)
            .frame(maxWidth: .infinity)
            .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.4), ST.stage], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(p.displayName).font(ST.font(38, .black)).tracking(-0.8).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 22)).foregroundStyle(ST.cyan)
                }
                Text([p.city, Catalog.artist.label].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(ST.font(15, .bold)).foregroundStyle(ST.muted)
            }
            .padding(.horizontal, ST.gutter)
            .padding(.bottom, 6)
        }
        .frame(height: 360)
    }

    private var stats: some View {
        HStack(spacing: 0) {
            stat(Catalog.lifetimePlayers.ro, "jucători")
            stat(Catalog.loyalFans.ro, "fani loiali")
            stat("\(Catalog.allSongs.count)", "piese")
        }
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(ST.surface))
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(ST.font(20, .black)).foregroundStyle(ST.text)
            Text(l).font(ST.font(12, .bold)).foregroundStyle(ST.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private func pinned(_ s: Song) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("FIXATĂ", systemImage: "pin.fill").font(ST.font(12, .black)).tracking(1.4).foregroundStyle(ST.gold)
            HStack(spacing: 14) {
                CoverArt(release: Catalog.release(s.releaseId), size: 72, radius: 16, showLabel: true)
                VStack(alignment: .leading, spacing: 4) {
                    songTitle(s).font(ST.font(18, .black)).lineLimit(1)
                    Text(s.isLive ? "Nou · publicat azi" : "\(s.takes.ro) duble")
                        .font(ST.font(13, .bold)).foregroundStyle(ST.muted)
                }
                Spacer(minLength: 4)
                Image(systemName: "play.fill").font(.system(size: 16, weight: .black)).foregroundStyle(.black)
                    .frame(width: 44, height: 44).background(Circle().fill(ST.pink))
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(ST.surface))
        }
    }

    private var popular: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Piese populare").font(ST.font(20, .black)).foregroundStyle(ST.text)
            ForEach(Array(Catalog.allSongs.sorted { $0.takes > $1.takes }.prefix(5).enumerated()), id: \.element.id) { i, s in
                HStack(spacing: 12) {
                    Text("\(i + 1)").font(ST.font(15, .black)).foregroundStyle(ST.dim).frame(width: 18)
                    CoverArt(release: Catalog.release(s.releaseId), size: 48, radius: 10, showLabel: true)
                    VStack(alignment: .leading, spacing: 2) {
                        songTitle(s, size: 16).font(ST.font(16, .heavy)).lineLimit(1)
                        Text("\(s.takes.ro) duble").font(ST.font(13, .semibold)).foregroundStyle(ST.muted)
                    }
                    Spacer()
                }
            }
        }
    }
}
