import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Upload an MP3 → pick the part → "AI" analysis → web Studio → publish on the artist's account.
struct NewSnippetFlow: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(StudioSession.self) private var session
    let onPublished: (Song) -> Void

    enum Step: Int, CaseIterable {
        case upload, range, analyzing, editor, publish
        var label: String {
            ["Încarcă", "Bucata", "AI", "Studio", "Publică"][rawValue]
        }
    }

    @State private var step: Step = .upload
    @State private var draft: SnippetDraft?
    @State private var web: StudioWebModel?
    @State private var importing = false
    @State private var picked: URL?

    var body: some View {
        VStack(spacing: 0) {
            if step != .editor {
                FlowHeader(step: step, onClose: { dismiss() })
            }
            Group {
                switch step {
                case .upload:
                    UploadStep(importing: $importing, picked: $picked) { d in draft = d; go(.range) }
                case .range:
                    if let draft { RangeStep(draft: draft, back: { go(.upload) }, next: { go(.analyzing) }) }
                case .analyzing:
                    if let draft {
                        AnalyzingStep(draft: draft, back: { go(.range) }) {
                            web = StudioWebModel(draft: draft, artist: Catalog.artist.name)
                            go(.editor)
                        }
                    }
                case .editor:
                    if let web {
                        EditorStep(model: web, back: { go(.analyzing) }, publish: { go(.publish) })
                    }
                case .publish:
                    if let draft { PublishStep(draft: draft, back: { go(.editor) }, done: finish) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
        }
        .background(ST.stage.ignoresSafeArea())
        .fileImporter(isPresented: $importing, allowedContentTypes: [.mp3, .mpeg4Audio, .wav, .audio]) { result in
            if case .success(let url) = result { picked = url }
        }
    }

    private func go(_ s: Step) {
        withAnimation(.snappy(duration: 0.3)) { step = s }
    }

    private func finish(_ song: Song) {
        onPublished(song)
        dismiss()
    }
}

// MARK: - Header

private struct FlowHeader: View {
    let step: NewSnippetFlow.Step
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("SNIPPET NOU").font(ST.font(12, .black)).tracking(1.6).foregroundStyle(ST.cyan)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .black)).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(Circle().fill(ST.surfaceHigh))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Închide")
            }
            HStack(spacing: 4) {
                ForEach(NewSnippetFlow.Step.allCases, id: \.self) { s in
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule()
                            .fill(s.rawValue <= step.rawValue ? ST.cyan : ST.surfaceHigh)
                            .frame(height: 4)
                        Text(s.label)
                            .font(ST.font(11, s == step ? .black : .bold))
                            .foregroundStyle(s == step ? ST.text : ST.dim)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, ST.gutter)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }
}

private struct PrimaryButton: View {
    let title: String
    var icon: String? = nil
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).font(.system(size: 16, weight: .black)) }
                Text(title).font(ST.font(18, .black))
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(Capsule().fill(enabled ? ST.cyan : ST.surfaceHigh))
            .shadow(color: enabled ? ST.cyan.opacity(0.4) : .clear, radius: 16)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

private func mmss(_ t: Double) -> String {
    let s = max(0, Int(t.rounded()))
    return String(format: "%d:%02d", s / 60, s % 60)
}

// MARK: - 1. Upload

private struct UploadStep: View {
    @Binding var importing: Bool
    @Binding var picked: URL?
    let ready: (SnippetDraft) -> Void
    @State private var loading = false
    @State private var error: String?
    @State private var showCatalog = false
    @State private var onPhone: [URL] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Din piesa ta,\nîn jocul fanilor.")
                .font(ST.font(34, .black)).tracking(-0.6).foregroundStyle(ST.text)
                .padding(.top, 18)
            Text("Încarci melodia, alegi bucata, iar AI-ul pregătește buzele pe fiecare silabă.")
                .font(ST.font(16, .semibold)).foregroundStyle(ST.muted)
                .padding(.top, 10)

            Button { importing = true } label: {
                VStack(spacing: 14) {
                    if loading {
                        ProgressView().tint(ST.cyan).scaleEffect(1.3)
                        Text("Citim piesa…").font(ST.font(17, .black)).foregroundStyle(ST.text)
                    } else {
                        Image(systemName: "waveform.badge.plus")
                            .font(.system(size: 44, weight: .bold))
                            .foregroundStyle(ST.cyan)
                        Text("Încarcă un MP3").font(ST.font(20, .black)).foregroundStyle(ST.text)
                        Text("din Fișiere · MP3, M4A sau WAV").font(ST.font(14, .semibold)).foregroundStyle(ST.muted)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 220)
                .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(ST.cyan.opacity(0.06)))
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(ST.cyan.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [8, 7]))
                )
            }
            .buttonStyle(.plain)
            .disabled(loading)
            .padding(.top, 28)

            if let error {
                Text(error).font(ST.font(14, .bold)).foregroundStyle(ST.miss).padding(.top, 12)
            }

            if !onPhone.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Pe telefon").font(ST.font(13, .black)).tracking(1.2).foregroundStyle(ST.dim)
                    ForEach(onPhone, id: \.self) { url in
                        Button { load(url) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "music.note")
                                    .font(.system(size: 16, weight: .bold)).foregroundStyle(ST.cyan)
                                    .frame(width: 40, height: 40)
                                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(ST.cyan.opacity(0.12)))
                                Text(url.deletingPathExtension().lastPathComponent)
                                    .font(ST.font(16, .heavy)).foregroundStyle(ST.text).lineLimit(1)
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(ST.dim)
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ST.surface))
                        }
                        .buttonStyle(.plain)
                        .disabled(loading)
                    }
                }
                .padding(.top, 20)
            }

            VStack(alignment: .leading, spacing: 12) {
                tip("music.mic", "Funcționează cu orice piesă a ta, chiar nelansată.")
                tip("sparkles", "Piesele livrate de Global Records sunt recunoscute și aliniate deja.")
                tip("lock.fill", "Rămâne privat până apeși Publică.")
            }
            .padding(.top, 28)

            Spacer()

            Button { showCatalog = true } label: {
                Text("Ai piesa doar în catalog? \(Text("Trimite-o la aliniere").foregroundStyle(ST.cyan))")
                    .font(ST.font(14, .bold)).foregroundStyle(ST.muted)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, ST.gutter)
        .onAppear { onPhone = Self.localAudio() }
        .onChange(of: picked) { _, url in
            if let url { picked = nil; load(url) }
        }
        .sheet(isPresented: $showCatalog) { AddSongSheet() }
    }

    private func tip(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundStyle(ST.lime).frame(width: 22)
            Text(text).font(ST.font(14, .semibold)).foregroundStyle(ST.text.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Audio already in the app's Documents (copied over USB or Finder), so the demo needs no Files picker.
    static func localAudio() -> [URL] {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let items = try? FileManager.default.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil)
        else { return [] }
        return items.filter { ["mp3", "m4a", "wav", "aac"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func load(_ picked: URL) {
        error = nil
        loading = true
        Task {
            do {
                let scoped = picked.startAccessingSecurityScopedResource()
                defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
                let local = FileManager.default.temporaryDirectory.appendingPathComponent(picked.lastPathComponent)
                try? FileManager.default.removeItem(at: local)
                try FileManager.default.copyItem(at: picked, to: local)
                let d = SnippetDraft(source: local)
                try await d.loadWaveform()
                loading = false
                ready(d)
            } catch {
                loading = false
                self.error = "Nu am putut citi fișierul. Încearcă un MP3."
            }
        }
    }
}

// MARK: - 2. Range

@Observable
private final class Previewer {
    var time: Double?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var timer: Timer?

    func toggle(_ url: URL, from: Double, to: Double) {
        if time != nil { stop(); return }
        if player == nil { player = try? AVAudioPlayer(contentsOf: url) }
        guard let player else { return }
        player.currentTime = from
        player.play()
        time = from
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, let p = self.player else { return }
            self.time = p.currentTime
            if p.currentTime >= to || !p.isPlaying { self.stop() }
        }
    }

    func stop() {
        player?.pause()
        timer?.invalidate()
        timer = nil
        time = nil
    }
}

private struct RangeStep: View {
    @Bindable var draft: SnippetDraft
    let back: () -> Void
    let next: () -> Void
    @State private var preview = Previewer()
    @FocusState private var lyricsFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Alege bucata").font(ST.font(30, .black)).tracking(-0.5).foregroundStyle(ST.text)
                    .padding(.top, 14)
                HStack(spacing: 8) {
                    Image(systemName: "music.note").foregroundStyle(ST.cyan)
                    Text("\(draft.fileName) · \(mmss(draft.duration))")
                        .lineLimit(1)
                }
                .font(ST.font(14, .bold)).foregroundStyle(ST.muted)
                .padding(.top, 6)

                RangeWaveform(draft: draft, playhead: preview.time)
                    .padding(.top, 26)
                    .onChange(of: draft.start) { preview.stop() }
                    .onChange(of: draft.end) { preview.stop() }

                HStack {
                    Text(mmss(0)).foregroundStyle(ST.dim)
                    Spacer()
                    Text(mmss(draft.duration)).foregroundStyle(ST.dim)
                }
                .font(ST.font(12, .bold))
                .padding(.top, 8)

                HStack(alignment: .center, spacing: 14) {
                    Button {
                        preview.toggle(draft.source, from: draft.start, to: draft.end)
                    } label: {
                        Image(systemName: preview.time == nil ? "play.fill" : "pause.fill")
                            .font(.system(size: 20, weight: .black))
                            .foregroundStyle(.black)
                            .frame(width: 56, height: 56)
                            .background(Circle().fill(.white))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(preview.time == nil ? "Ascultă bucata" : "Pauză")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(mmss(draft.start)) → \(mmss(draft.end))")
                            .font(ST.font(24, .black)).foregroundStyle(ST.text)
                            .contentTransition(.numericText())
                        Text("\(Int(draft.length.rounded())) secunde · între 8 și 60")
                            .font(ST.font(13, .bold)).foregroundStyle(ST.muted)
                    }
                    Spacer()
                }
                .padding(.top, 22)

                Text("Trage de margini sau mută toată bucata. Refrenul merge cel mai bine.")
                    .font(ST.font(13, .semibold)).foregroundStyle(ST.dim)
                    .padding(.top, 14)

                if draft.needsLyrics {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Versurile bucății").font(ST.font(17, .black)).foregroundStyle(ST.text)
                        Text("Câte un vers pe rând. AI-ul le potrivește pe voce.")
                            .font(ST.font(13, .semibold)).foregroundStyle(ST.muted)
                        TextEditor(text: $draft.lyrics)
                            .focused($lyricsFocused)
                            .font(ST.font(16, .semibold))
                            .foregroundStyle(ST.text)
                            .scrollContentBackground(.hidden)
                            .padding(10)
                            .frame(height: 140)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ST.surface))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(lyricsFocused ? ST.cyan : ST.line, lineWidth: 1))
                    }
                    .padding(.top, 26)
                }
            }
            .padding(.horizontal, ST.gutter)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button(action: { preview.stop(); back() }) {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .black)).foregroundStyle(.white)
                        .frame(width: 58, height: 58).background(Circle().fill(ST.surfaceHigh))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Înapoi")
                PrimaryButton(title: "Analizează cu AI", icon: "sparkles",
                              enabled: !draft.needsLyrics || !draft.lyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    preview.stop()
                    next()
                }
            }
            .padding(.horizontal, ST.gutter)
            .padding(.vertical, 10)
            .background(ST.stage)
        }
        .onDisappear { preview.stop() }
    }
}

private struct RangeWaveform: View {
    @Bindable var draft: SnippetDraft
    let playhead: Double?
    @State private var origin: (Double, Double)?

    private let height: CGFloat = 132

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let dur = max(1, draft.duration)
            let x: (Double) -> CGFloat = { CGFloat($0 / dur) * w }
            let toTime: (CGFloat) -> Double = { Double($0 / w) * dur }

            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    let n = draft.peaks.count
                    guard n > 0 else { return }
                    let bw = size.width / CGFloat(n)
                    for (i, p) in draft.peaks.enumerated() {
                        let t = (Double(i) + 0.5) / Double(n) * dur
                        let on = t >= draft.start && t <= draft.end
                        let h = max(3, CGFloat(p) * size.height * 0.86)
                        let r = CGRect(x: CGFloat(i) * bw + bw * 0.18, y: (size.height - h) / 2, width: bw * 0.64, height: h)
                        ctx.fill(Path(roundedRect: r, cornerRadius: bw * 0.32), with: .color(on ? ST.pink : ST.lineHigh))
                    }
                }

                // Selection: drag inside to move the whole part.
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(ST.pink.opacity(0.10))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ST.pink, lineWidth: 2))
                    .frame(width: max(1, x(draft.end) - x(draft.start)), height: height)
                    .offset(x: x(draft.start))
                    .gesture(DragGesture(minimumDistance: 2).onChanged { v in
                        let o = origin ?? (draft.start, draft.end)
                        origin = o
                        let len = o.1 - o.0
                        let s = min(max(0, o.0 + toTime(v.translation.width)), dur - len)
                        draft.start = s.rounded()
                        draft.end = draft.start + len
                    }.onEnded { _ in origin = nil })

                if let playhead {
                    Rectangle().fill(.white).frame(width: 2, height: height + 12)
                        .offset(x: x(playhead) - 1, y: -6)
                        .allowsHitTesting(false)
                }

                handle(at: x(draft.start)) { dx in
                    let o = origin ?? (draft.start, draft.end)
                    origin = o
                    let s = o.0 + toTime(dx)
                    draft.start = min(max(max(0, o.1 - SnippetDraft.maxLength), s), o.1 - SnippetDraft.minLength).rounded()
                }
                handle(at: x(draft.end)) { dx in
                    let o = origin ?? (draft.start, draft.end)
                    origin = o
                    let e = o.1 + toTime(dx)
                    draft.end = max(min(min(dur, o.0 + SnippetDraft.maxLength), e), o.0 + SnippetDraft.minLength).rounded()
                }
            }
        }
        .frame(height: height)
    }

    private func handle(at px: CGFloat, drag: @escaping (CGFloat) -> Void) -> some View {
        Capsule()
            .fill(.white)
            .frame(width: 10, height: 52)
            .shadow(color: .black.opacity(0.5), radius: 4)
            .frame(width: 44, height: height)
            .contentShape(Rectangle())
            .offset(x: px - 22)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag($0.translation.width) }.onEnded { _ in origin = nil })
    }
}

// MARK: - 3. AI analysis (the pitch: a staged loading, the real work is quick)

private struct AnalyzingStep: View {
    let draft: SnippetDraft
    let back: () -> Void
    let open: () -> Void
    @State private var done = 0
    @State private var finished = false
    @State private var failed = false
    @State private var pulse = false

    private var steps: [String] {
        [draft.package == nil ? "Ascultăm piesa" : "Recunoaștem piesa",
         "Separăm vocea de instrumental",
         "Aliniem versurile pe silabe",
         "Citim forma buzelor pe fiecare sunet"]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Circle().fill(ST.pink.opacity(0.25)).frame(width: 150, height: 150).blur(radius: 30)
                    .scaleEffect(pulse ? 1.15 : 0.85)
                Circle()
                    .fill(LinearGradient(colors: [ST.pink, ST.pinkDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 104, height: 104)
                    .overlay {
                        if finished {
                            Image(systemName: failed ? "exclamationmark" : "checkmark")
                                .font(.system(size: 40, weight: .black)).foregroundStyle(.white)
                                .transition(.scale.combined(with: .opacity))
                        } else {
                            Text("AI").font(ST.font(34, .black)).foregroundStyle(.white)
                        }
                    }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 36)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
            }

            Text(finished ? (failed ? "Ceva n-a mers" : "Gata de editat") : "AI-ul ascultă…")
                .font(ST.font(28, .black)).foregroundStyle(ST.text)
                .frame(maxWidth: .infinity)
                .padding(.top, 26)
                .contentTransition(.opacity)

            VStack(alignment: .leading, spacing: 16) {
                ForEach(steps.indices, id: \.self) { i in
                    HStack(spacing: 14) {
                        ZStack {
                            if i < done {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(ST.lime)
                            } else if i == done && !finished {
                                ProgressView().tint(ST.cyan)
                            } else {
                                Circle().stroke(ST.line, lineWidth: 2).frame(width: 18, height: 18)
                            }
                        }
                        .font(.system(size: 22))
                        .frame(width: 26)
                        Text(steps[i]).font(ST.font(16, i <= done ? .heavy : .semibold))
                            .foregroundStyle(i <= done ? ST.text : ST.dim)
                    }
                }
            }
            .padding(.top, 28)

            if finished && !failed {
                resultCard
                    .padding(.top, 26)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            Spacer()

            if finished {
                if failed {
                    PrimaryButton(title: "Înapoi la bucată", action: back)
                } else {
                    PrimaryButton(title: "Deschide în Studio", icon: "slider.horizontal.3", action: open)
                }
            }
        }
        .padding(.horizontal, ST.gutter)
        .padding(.bottom, 12)
        .task { await run() }
    }

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if draft.package != nil {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(ST.cyan)
                    Text("Recunoscută: \(draft.title) · \(Catalog.artist.name)")
                        .font(ST.font(15, .black)).foregroundStyle(ST.text)
                }
            }
            HStack(spacing: 8) {
                chip("\(draft.lineCount)", "versuri")
                chip("\(draft.words.count)", "cuvinte")
                chip("\(draft.phoneCount)", "sunete")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ST.surface))
    }

    private func chip(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(ST.font(22, .black)).foregroundStyle(ST.lime)
            Text(l).font(ST.font(12, .bold)).foregroundStyle(ST.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func run() async {
        guard !finished else { return }
        done = 0
        async let work: Void = draft.analyze()
        for i in steps.indices {
            try? await Task.sleep(for: .milliseconds(850 + i * 300))
            withAnimation(.snappy) { done = i + 1 }
        }
        do { try await work } catch { failed = true }
        if draft.words.isEmpty { failed = true }
        withAnimation(.spring(duration: 0.5)) { finished = true }
    }
}

// MARK: - 4. Web Studio

private struct EditorStep: View {
    let model: StudioWebModel
    let back: () -> Void
    let publish: () -> Void
    @State private var showTip = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .black)).foregroundStyle(.white)
                        .frame(width: 36, height: 36).background(Circle().fill(ST.surfaceHigh))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Înapoi")
                VStack(alignment: .leading, spacing: 0) {
                    Text("STUDIO").font(ST.font(11, .black)).tracking(1.6).foregroundStyle(ST.cyan)
                    Text(model.draft.title).font(ST.font(16, .black)).foregroundStyle(ST.text).lineLimit(1)
                }
                Spacer()
                Text(model.lastSave == nil ? "versiunea AI" : "salvat ✓")
                    .font(ST.font(12, .bold))
                    .foregroundStyle(model.lastSave == nil ? ST.muted : ST.lime)
                Button {
                    Task { await model.save(); publish() }
                } label: {
                    Text("Publică").font(ST.font(15, .black)).foregroundStyle(.black)
                        .padding(.horizontal, 16).frame(height: 36)
                        .background(Capsule().fill(ST.cyan))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(ST.stage)

            if showTip {
                HStack(spacing: 10) {
                    Image(systemName: "hand.draw.fill").foregroundStyle(ST.gold)
                    Text("Trage cuvintele și sunetele pe forma de undă ca buzele să cadă exact pe voce.")
                        .font(ST.font(13, .semibold)).foregroundStyle(ST.text)
                    Spacer(minLength: 4)
                    Button { withAnimation { showTip = false } } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .black)).foregroundStyle(ST.muted)
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(ST.gold.opacity(0.1))
            }

            StudioWebView(model: model)
                .ignoresSafeArea(edges: .bottom)
        }
    }
}

// MARK: - 5. Publish

private struct PublishStep: View {
    @Environment(StudioSession.self) private var session
    @Bindable var draft: SnippetDraft
    let back: () -> Void
    let done: (Song) -> Void
    @State private var notifyFans = true
    @State private var challenge = true
    @State private var state = 0   // 0 ready, 1 publishing, 2 live
    @State private var songId = ""
    @State private var covers: [UIImage] = []
    @State private var cover: UIImage?
    @State private var pick: PhotosPickerItem?

    /// A recognised song keeps its real release; anything else becomes its own snippet release.
    private var release: Release {
        if let id = draft.package?.releaseId { return Catalog.release(id) }
        return Release(id: "rel-\(songId)", title: draft.title, kind: .snippet, date: "12 dec 2026", year: 2026,
                       art: ArtStyle(top: ST.cyan, bottom: Color(hex: "#0B1640"), label: ""))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if state == 2 {
                live
            } else {
                form
            }
        }
        .padding(.horizontal, ST.gutter)
        .padding(.bottom, 12)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Publică snippetul").font(ST.font(30, .black)).tracking(-0.5).foregroundStyle(ST.text)
                .padding(.top, 14)

            HStack(spacing: 14) {
                coverImage(cover, size: 76, radius: 18)
                VStack(alignment: .leading, spacing: 4) {
                    TextField("Titlu", text: $draft.title)
                        .font(ST.font(22, .black)).foregroundStyle(ST.text)
                    Text("\(Catalog.artist.name) · \(mmss(draft.start))–\(mmss(draft.end)) · \(Int(draft.length.rounded())) s")
                        .font(ST.font(14, .bold)).foregroundStyle(ST.muted)
                    Text("\(draft.words.count) cuvinte · \(draft.phoneCount) sunete\(draft.savedInStudio ? " · editat în Studio" : "")")
                        .font(ST.font(13, .bold)).foregroundStyle(draft.savedInStudio ? ST.lime : ST.dim)
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ST.surface))
            .padding(.top, 20)

            coverPicker
                .padding(.top, 18)

            VStack(spacing: 0) {
                Toggle(isOn: $notifyFans) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Anunță fanii").font(ST.font(16, .heavy)).foregroundStyle(ST.text)
                        Text("\(Catalog.lifetimePlayers.ro) jucători primesc notificare")
                            .font(ST.font(13, .semibold)).foregroundStyle(ST.muted)
                    }
                }
                .padding(.vertical, 12)
                Rectangle().fill(ST.line).frame(height: 1)
                Toggle(isOn: $challenge) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Provocare de lansare").font(ST.font(16, .heavy)).foregroundStyle(ST.text)
                        Text("Cea mai bună dublă din prima săptămână primește repost")
                            .font(ST.font(13, .semibold)).foregroundStyle(ST.muted)
                    }
                }
                .padding(.vertical, 12)
            }
            .tint(ST.cyan)
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ST.surface))
            .padding(.top, 12)

            Spacer()

            HStack(spacing: 10) {
                Button(action: back) {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 17, weight: .black)).foregroundStyle(.white)
                        .frame(width: 58, height: 58).background(Circle().fill(ST.surfaceHigh))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Înapoi în Studio")
                PrimaryButton(title: state == 1 ? "Publicăm…" : "Publică pe \(Catalog.artist.name)",
                              icon: state == 1 ? nil : "paperplane.fill", enabled: state == 0) {
                    Task {
                        withAnimation { state = 1 }
                        try? await Task.sleep(for: .milliseconds(1400))
                        session.publish(makeSong(), release: draft.package == nil ? release : nil, cover: cover)
                        withAnimation(.spring(duration: 0.5)) { state = 2 }
                    }
                }
            }
        }
    }

    private var live: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack(alignment: .bottomTrailing) {
                coverImage(cover, size: 190, radius: 34)
                    .shadow(color: ST.cyan.opacity(0.35), radius: 30)
                Circle().fill(ST.lime).frame(width: 58, height: 58)
                    .overlay(Image(systemName: "checkmark").font(.system(size: 26, weight: .black)).foregroundStyle(.black))
                    .overlay(Circle().stroke(ST.stage, lineWidth: 5))
                    .offset(x: 14, y: 14)
            }
            .transition(.scale)
            Text("E live!").font(ST.font(40, .black)).foregroundStyle(ST.text).padding(.top, 26)
            Text("Fanii pot da play la „\(draft.title)” chiar acum\(notifyFans ? " și primesc notificare" : "").")
                .font(ST.font(16, .semibold)).foregroundStyle(ST.muted)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            Spacer()
            PrimaryButton(title: "Vezi în Piesele tale") { done(makeSong()) }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Cover

    private var coverPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("COPERTA").font(ST.font(12, .black)).tracking(1.5).foregroundStyle(ST.muted)
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    PhotosPicker(selection: $pick, matching: .images) {
                        VStack(spacing: 6) {
                            Image(systemName: "photo.badge.plus").font(.system(size: 22, weight: .bold))
                            Text("Din Poze").font(ST.font(12, .black))
                        }
                        .foregroundStyle(ST.cyan)
                        .frame(width: 84, height: 84)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ST.cyan.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(ST.cyan.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    }
                    ForEach(covers.indices, id: \.self) { i in
                        let img = covers[i]
                        Button { withAnimation(.snappy) { cover = img } } label: {
                            coverImage(img, size: 84, radius: 16)
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(cover === img ? ST.cyan : .clear, lineWidth: 3))
                                .overlay(alignment: .topTrailing) {
                                    if cover === img {
                                        Image(systemName: "checkmark.circle.fill").font(.system(size: 20))
                                            .foregroundStyle(.black, ST.cyan).padding(5)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
            }
            .scrollIndicators(.hidden)
        }
        .onAppear {
            if songId.isEmpty { songId = draft.package?.id ?? "snippet-\(Int(Date().timeIntervalSince1970))" }
            if covers.isEmpty { buildCovers() }
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    let sq = img.squared(800)
                    covers.insert(sq, at: 0)
                    withAnimation(.snappy) { cover = sq }
                }
                pick = nil
            }
        }
    }

    private func coverImage(_ img: UIImage?, size: CGFloat, radius: CGFloat) -> some View {
        Group {
            if let img {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [ST.cyan, Color(hex: "#0B1640")], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// Choices: the release's own cover, generated title covers, the artist photo and the albums' covers.
    private func buildCovers() {
        var out: [UIImage] = []
        if let id = draft.package?.releaseId, let c = LicensedMedia.cover(for: id) { out.append(c) }
        let palettes: [(Color, Color, Color)] = [
            (ST.pink, Color(hex: "#2A0012"), .white),
            (ST.cyan, Color(hex: "#06202E"), .black),
            (ST.lime, Color(hex: "#1C2A00"), .black),
            (ST.gold, Color(hex: "#3A1A00"), .black),
        ]
        for (a, b, ink) in palettes {
            let r = ImageRenderer(content: GeneratedCover(title: draft.title, artist: Catalog.artist.name, top: a, bottom: b, ink: ink))
            r.scale = 1
            if let img = r.uiImage { out.append(img) }
        }
        if let photo = session.artistPhoto { out.append(photo.squared(640)) }
        for id in ["mrs", "mgdq"] { if let c = LicensedMedia.cover(for: id) { out.append(c) } }
        covers = out
        cover = out.first
    }

    private func makeSong() -> Song {
        let id = songId
        return Song(id: id, title: draft.title, feat: nil, releaseId: release.id, youtube: nil,
                    takes: 0, avgScore: 0, sync: 0, trend7: 0, practice: 0, shares: 0,
                    addedToApp: "12 dec 2026", addedOrder: 1000, lines: draft.publishedLines)
    }
}

/// A title cover drawn for a new snippet: colour field, big title, artist name, lips mark.
private struct GeneratedCover: View {
    let title: String
    let artist: String
    let top: Color
    let bottom: Color
    let ink: Color

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: 260))
                .frame(width: 520)
                .offset(x: 260, y: -220)
            Text("💋").font(.system(size: 120)).offset(x: 430, y: 40)
            VStack(alignment: .leading, spacing: 10) {
                Text(artist.uppercased())
                    .font(.system(size: 34, weight: .black, design: .rounded)).tracking(4)
                    .foregroundStyle(ink.opacity(0.75))
                Spacer()
                Text(title)
                    .font(.system(size: 120, weight: .black, design: .rounded)).tracking(-4)
                    .foregroundStyle(ink)
                    .lineLimit(3)
                    .minimumScaleFactor(0.4)
                Text("SNIPPET · BUZELETALE")
                    .font(.system(size: 26, weight: .heavy, design: .rounded)).tracking(3)
                    .foregroundStyle(ink.opacity(0.6))
            }
            .padding(48)
        }
        .frame(width: 600, height: 600)
    }
}
