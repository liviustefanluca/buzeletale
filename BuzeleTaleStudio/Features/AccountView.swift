import SwiftUI

struct AccountView: View {
    @Environment(StudioSession.self) private var session
    @State private var editing = false
    @State private var previewing = false

    var body: some View {
        @Bindable var session = session
        let a = Catalog.artist
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Cont").font(ST.font(32, .black)).tracking(-0.6).foregroundStyle(ST.text)
                    .padding(.top, 20)

                HStack(spacing: 14) {
                    ArtistPhoto(size: 64)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(session.profile.displayName).font(ST.font(22, .black)).foregroundStyle(ST.text)
                                .lineLimit(1).minimumScaleFactor(0.7)
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(ST.cyan)
                        }
                        Text("\(a.realName) · \(a.origin)").font(ST.font(14, .semibold)).foregroundStyle(ST.muted)
                        Text("\(a.label) · activ din \(String(a.since))").font(ST.font(14, .semibold)).foregroundStyle(ST.muted)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("PROFIL PUBLIC").font(ST.font(12, .black)).tracking(1.7).foregroundStyle(ST.muted)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(session.profile.bio.isEmpty ? "Fără descriere încă." : session.profile.bio)
                            .font(ST.font(15, .semibold))
                            .foregroundStyle(session.profile.bio.isEmpty ? ST.dim : ST.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if !session.profile.visibleLinks.isEmpty {
                            ScrollView(.horizontal) {
                                HStack(spacing: 12) {
                                    ForEach(session.profile.visibleLinks) { l in
                                        Label(l.value, systemImage: l.platform.icon)
                                            .font(ST.font(12, .bold)).foregroundStyle(ST.cyan).lineLimit(1)
                                    }
                                }
                            }
                            .scrollIndicators(.hidden)
                        }
                        HStack(spacing: 10) {
                            Button { editing = true } label: {
                                profileButton("Editează", icon: "pencil", ink: .black)
                                    .background(Capsule().fill(ST.cyan))
                            }
                            Button { previewing = true } label: {
                                profileButton("Vezi ca fan", icon: "eye.fill", ink: ST.text)
                                    .background(Capsule().fill(ST.surfaceHigh))
                                    .overlay(Capsule().stroke(ST.line, lineWidth: 1))
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(ST.surface))
                }

                group("În BuzeleTale") {
                    info("Piese în aplicație", "\(Catalog.allSongs.count)")
                    divider
                    info("Albume și single-uri", "\(Catalog.releases.count)")
                    divider
                    info("Piese în verificare", "\(session.submitted.count)")
                }

                group("Echipa") {
                    member("Management", "studio@themotans.demo", "Acces complet")
                    divider
                    member("Casa de discuri", a.label, "Doar statistici")
                }

                group("Notificări") {
                    Toggle(isOn: $session.notifyTop) {
                        Text("Când o piesă intră în top 10").font(ST.font(15, .heavy)).foregroundStyle(ST.text)
                    }
                    .tint(ST.cyan)
                    .padding(.vertical, 12)
                    divider
                    Toggle(isOn: $session.weeklyReport) {
                        Text("Raport săptămânal").font(ST.font(15, .heavy)).foregroundStyle(ST.text)
                    }
                    .tint(ST.cyan)
                    .padding(.vertical, 12)
                }

                Button {
                    session.signedIn = false
                } label: {
                    Text("Ieși din Studio")
                        .font(ST.font(16, .black))
                        .foregroundStyle(ST.miss)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ST.surface))
                }
                .buttonStyle(.plain)

                Text("Date demo: catalogul The Motans e real, cifrele din BuzeleTale sunt simulate.")
                    .font(ST.font(12, .semibold))
                    .foregroundStyle(ST.dim)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, ST.gutter)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .background(ST.stage.ignoresSafeArea())
        .sheet(isPresented: $editing) { EditProfileView() }
        .sheet(isPresented: $previewing) { PublicProfileView() }
    }

    private var divider: some View { Rectangle().fill(ST.line).frame(height: 1) }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(ST.font(12, .black)).tracking(1.7).foregroundStyle(ST.muted)
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 16)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(ST.surface))
        }
    }

    private func info(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(ST.font(15, .heavy)).foregroundStyle(ST.text)
            Spacer()
            Text(value).font(ST.font(15, .black)).foregroundStyle(ST.cyan)
        }
        .padding(.vertical, 14)
    }

    private func member(_ role: String, _ who: String, _ access: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(role).font(ST.font(15, .heavy)).foregroundStyle(ST.text)
                Text(who).font(ST.font(13, .semibold)).foregroundStyle(ST.muted)
            }
            Spacer()
            Text(access).font(ST.font(12, .black)).foregroundStyle(ST.lime)
                .padding(.horizontal, 10).frame(height: 26)
                .background(Capsule().fill(ST.lime.opacity(0.14)))
        }
        .padding(.vertical, 12)
    }
}

private func profileButton(_ title: String, icon: String, ink: Color) -> some View {
    HStack(spacing: 7) {
        Image(systemName: icon).font(.system(size: 13, weight: .black))
        Text(title).font(ST.font(15, .black))
    }
    .foregroundStyle(ink)
    .lineLimit(1)
    .frame(maxWidth: .infinity)
    .frame(height: 44)
}
