import AVKit
import SwiftUI

/// Song page: cover, leaderboard, the one-take button, and the performer reference.
struct SongDetailView: View {
    let song: Song

    @State private var entries: [LeaderboardEntry] = []
    @State private var reference: ReferenceTrack?
    @State private var myHandle: String? = Services.profile.handle
    @State private var launch: SongDetailLaunch?
    @State private var video: SongDetailVideo?
    @State private var confirmDeleteReference = false
    @State private var playTaps = 0

    private var color: Color { Color(hex: song.coverHex) }
    private var takeLength: TimeInterval { max(0, song.takeEnd - song.takeStart) }
    private var top: [LeaderboardEntry] { Array(entries.prefix(10)) }
    /// Your best entry when it is outside the top 10.
    private var myRowOutsideTop: (rank: Int, entry: LeaderboardEntry)? {
        guard let i = entries.firstIndex(where: { HomeFormat.isMine($0.handle, myHandle) }), i >= 10 else { return nil }
        return (i + 1, entries[i])
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    coverHeader
                    playSection
                    leaderboardSection
                    referenceSection
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 48)
            }
            .scrollIndicators(.hidden)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .onAppear(perform: refresh)
        .fullScreenCover(item: $launch, onDismiss: refresh) { item in
            Services.makeTakeFlow(song, item.mode) { launch = nil }
        }
        .sheet(item: $video) { item in
            SongDetailVideoSheet(url: item.url, title: song.title)
        }
        .confirmationDialog("Ștergi referința?", isPresented: $confirmDeleteReference, titleVisibility: .visible) {
            Button("Șterge referința", role: .destructive) {
                Services.references.delete(songId: song.id)
                refresh()
            }
            Button("Anulează", role: .cancel) {}
        } message: {
            Text("Jucătorii vor fi punctați din nou fără referință.")
        }
    }

    // MARK: Sections

    private var coverHeader: some View {
        VStack(alignment: .leading, spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .fill(LinearGradient(colors: [color, color.opacity(0.35), .black],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(song.title.first.map { String($0).uppercased() } ?? "♪")
                    .font(Theme.display(220))
                    .foregroundStyle(.white.opacity(0.1))
                    .offset(x: 70, y: 20)
                Image(systemName: "mouth.fill")
                    .font(.system(size: 92, weight: .black))
                    .foregroundStyle(.white)
                    .shadow(color: color, radius: 28)
            }
            .frame(height: 240)
            .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).stroke(color.opacity(0.6), lineWidth: 1))
            .shadow(color: color.opacity(0.4), radius: 30)

            VStack(alignment: .leading, spacing: 6) {
                Text(song.title)
                    .font(Theme.display(32))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(song.artist)
                    .font(Theme.body(18, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }

            HStack(spacing: 8) {
                HomeBadge(text: "DUBLA: \(HomeFormat.seconds(takeLength))", color: Theme.lime, systemImage: "timer")
                HomeBadge(text: "\(song.takeWords.count) CUVINTE", color: Theme.textSecondary, systemImage: "text.quote")
                if reference != nil {
                    HomeBadge(text: "REFERINȚĂ", color: Theme.cyan, systemImage: "waveform")
                }
            }
        }
        .padding(.top, 4)
    }

    private var playSection: some View {
        VStack(spacing: 10) {
            Button {
                playTaps += 1
                launch = .compete
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "record.circle.fill")
                    Text("JOACĂ · O SINGURĂ DUBLĂ")
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .buttonStyle(HomePrimaryButtonStyle())
            .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: playTaps)

            Text("Ai o singură încercare. Fiecare cuvânt contează.")
                .font(Theme.body(14, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
        }
    }

    private var leaderboardSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HomeSectionTitle(text: "CLASAMENT")
                if !entries.isEmpty {
                    Text("\(entries.count) \(entries.count == 1 ? "dublă" : "dubluri")")
                        .font(Theme.body(13, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            if top.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nimeni nu a jucat încă.")
                        .font(Theme.body(18, weight: .heavy))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Fii primul pe locul 1.")
                        .font(Theme.body(15, weight: .medium))
                        .foregroundStyle(Theme.lime)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.surface))
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(top.enumerated()), id: \.element.id) { index, entry in
                        row(rank: index + 1, entry: entry)
                    }
                    if let mine = myRowOutsideTop {
                        Image(systemName: "ellipsis")
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.vertical, 2)
                        row(rank: mine.rank, entry: mine.entry)
                    }
                }
            }
        }
    }

    private func row(rank: Int, entry: LeaderboardEntry) -> some View {
        let mine = HomeFormat.isMine(entry.handle, myHandle)
        let videoURL = entry.videoPath.flatMap { path -> URL? in
            FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
        return Button {
            if let videoURL { video = SongDetailVideo(url: videoURL) }
        } label: {
            HStack(spacing: 14) {
                HomeRankBadge(rank: rank)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(HomeFormat.handle(entry.handle))
                            .font(Theme.body(17, weight: .heavy))
                            .foregroundStyle(mine ? Theme.pink : Theme.textPrimary)
                            .lineLimit(1)
                        if mine {
                            Text("TU")
                                .font(Theme.body(10, weight: .black))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Theme.pink))
                        }
                    }
                    HStack(spacing: 6) {
                        Text("precizie \(HomeFormat.percent(entry.accuracy))")
                        if entry.maxCombo > 1 { Text("· combo x\(entry.maxCombo)") }
                    }
                    .font(Theme.body(12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 8)
                Text(HomeFormat.score(entry.score))
                    .font(Theme.display(22))
                    .foregroundStyle(rank == 1 ? Theme.lime : Theme.textPrimary)
                    .monospacedDigit()
                if videoURL != nil {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.pink)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(mine ? Theme.pink.opacity(0.16) : Theme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(mine ? Theme.pink.opacity(0.8) : Color.clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(HomeCardPressStyle())
        .disabled(videoURL == nil)
    }

    private var referenceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HomeSectionTitle(text: "REFERINȚA")
            VStack(alignment: .leading, spacing: 14) {
                Text("Artistul (sau tu) cântă o dată, iar jucătorii sunt comparați cu buzele lui.")
                    .font(Theme.body(15, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let reference {
                    HStack(spacing: 10) {
                        Image(systemName: "waveform.circle.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(Theme.cyan)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Referință: \(HomeFormat.handle(reference.performer))")
                                .font(Theme.body(16, weight: .heavy))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            Text(HomeFormat.date(reference.recordedAt))
                                .font(Theme.body(13, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Button {
                            confirmDeleteReference = true
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(Theme.miss)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(Theme.miss.opacity(0.12)))
                        }
                        .accessibilityLabel("Șterge referința")
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surfaceHigh))
                }

                Button {
                    launch = .reference
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.wave.2.fill")
                        Text("Înregistrează referința")
                    }
                }
                .buttonStyle(HomeSecondaryButtonStyle())
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.cyan.opacity(0.2), lineWidth: 1))
        }
    }

    // MARK: Data

    private func refresh() {
        entries = Services.leaderboard.entries(songId: song.id)
        reference = Services.references.reference(songId: song.id)
        myHandle = Services.profile.handle
    }
}

enum SongDetailLaunch: String, Identifiable {
    case compete, reference
    var id: String { rawValue }
    var mode: TakeMode { self == .compete ? .compete : .reference }
}

struct SongDetailVideo: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// Plays a saved take and offers the share sheet.
struct SongDetailVideoSheet: View {
    let url: URL
    let title: String
    @State private var player: AVPlayer?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 16) {
                HStack {
                    Button("Închide") { dismiss() }
                        .font(Theme.body(16, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    ShareLink(item: url, subject: Text(title), message: Text("Am dat lip-sync pe \(title) în BuzeleTale. Bate-mă dacă poți!")) {
                        Label("Trimite", systemImage: "square.and.arrow.up")
                            .font(Theme.body(16, weight: .heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(height: 40)
                            .background(Capsule().fill(Theme.pink))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)

                if let player {
                    VideoPlayer(player: player)
                        .aspectRatio(9.0 / 16.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .padding(.horizontal, 20)
                }
                Spacer(minLength: 0)
            }
        }
        .onAppear {
            let p = AVPlayer(url: url)
            player = p
            p.play()
        }
        .onDisappear { player?.pause() }
        .presentationBackground(Theme.background)
    }
}
