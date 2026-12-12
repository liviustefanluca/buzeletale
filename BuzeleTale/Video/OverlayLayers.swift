import AVFoundation
import CoreText
import Foundation
import QuartzCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// Builds the animated CALayer overlay burned into the exported video.
// Every time here is VIDEO time: vt = songTime - rawVideoFirstSongTime.
// The root layer sets isGeometryFlipped, so all frames below use a top-left origin (y grows down).

// MARK: - Palette and fonts

enum OverlayPalette {
    static let pink = hex("#FF2D6F")
    static let lime = hex("#C6FF3D")
    static let cyan = hex("#3DE0FF")
    static let miss = hex("#FF5A36")
    /// Verdict ladder, same values as Theme: PERFECT green, BUN yellow-green, APROAPE yellow-orange, RATAT orange-red.
    static let perfectGreen = hex("#3EE07F")
    static let goodYellowGreen = hex("#C7E84A")
    static let almostYellowOrange = hex("#FFB43A")
    static let missMuted = hex("#C9634D")
    /// Unjudged lyric fill.
    static let lyricWhite = CGColor(red: 1, green: 1, blue: 1, alpha: 0.92)
    static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    static let secondary = CGColor(red: 1, green: 1, blue: 1, alpha: 0.7)
    static let black = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
    static let clear = CGColor(red: 0, green: 0, blue: 0, alpha: 0)

    static func hex(_ value: String, alpha: CGFloat = 1) -> CGColor {
        UIColor(hex: value).withAlphaComponent(alpha).cgColor
    }

    static func shade(_ alpha: CGFloat) -> CGColor { CGColor(red: 0, green: 0, blue: 0, alpha: alpha) }

    static func color(for judgement: Judgement) -> CGColor {
        switch judgement {
        case .perfect: return perfectGreen
        case .good: return goodYellowGreen
        case .almost: return almostYellowOrange
        case .miss: return missMuted
        }
    }
}

enum OverlayFont {
    /// Heavy rounded system font, like Theme.display.
    static func heavy(_ size: CGFloat) -> CTFont { system(size, black: true) }
    /// Bold rounded system font, like Theme.body.
    static func bold(_ size: CGFloat) -> CTFont { system(size, black: false) }

    private static func system(_ size: CGFloat, black: Bool) -> CTFont {
        #if canImport(UIKit)
        let base = UIFont.systemFont(ofSize: size, weight: black ? .black : .bold)
        if let rounded = base.fontDescriptor.withDesign(.rounded) {
            return UIFont(descriptor: rounded, size: size) as CTFont
        }
        return base as CTFont
        #else
        let base = NSFont.systemFont(ofSize: size, weight: black ? .black : .bold)
        if let rounded = base.fontDescriptor.withDesign(.rounded), let font = NSFont(descriptor: rounded, size: size) {
            return font as CTFont
        }
        return base as CTFont
        #endif
    }
}

// MARK: - Text helpers

enum OverlayText {
    static func attributed(_ string: String, font: CTFont, color: CGColor, kern: CGFloat = 0,
                           alignment: NSTextAlignment = .left, lineHeightMultiple: CGFloat = 0) -> NSMutableAttributedString {
        // NSParagraphStyle (not CTParagraphStyle): CATextLayer ignores the CoreText paragraph alignment.
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        if lineHeightMultiple > 0 { paragraph.lineHeightMultiple = lineHeightMultiple }
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            .paragraphStyle: paragraph,
        ]
        if kern != 0 { attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = kern }
        return NSMutableAttributedString(string: string, attributes: attributes)
    }

    static func measure(_ text: NSAttributedString, maxWidth: CGFloat = 4000) -> CGSize {
        let setter = CTFramesetterCreateWithAttributedString(text as CFAttributedString)
        let size = CTFramesetterSuggestFrameSizeWithConstraints(
            setter, CFRange(location: 0, length: 0), nil,
            CGSize(width: maxWidth, height: .greatestFiniteMagnitude), nil)
        return CGSize(width: ceil(size.width) + 4, height: ceil(size.height) + 2)
    }

    /// A text layer sized to fit `text`. Position it with `frame.origin` (or set anchorPoint first).
    static func layer(_ text: NSAttributedString, maxWidth: CGFloat = 4000, wrapped: Bool = false) -> CATextLayer {
        let layer = CATextLayer()
        layer.string = text
        layer.contentsScale = 2
        layer.isWrapped = wrapped
        if wrapped,
           let style = text.length > 0 ? text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle : nil,
           style.alignment == .center {
            layer.alignmentMode = .center
        }
        layer.truncationMode = .none
        let size = measure(text, maxWidth: maxWidth)
        layer.bounds = CGRect(origin: .zero, size: CGSize(width: wrapped ? maxWidth : size.width, height: size.height))
        return layer
    }

    /// Single-line label with the font size reduced until it fits `maxWidth`.
    static func fittedLabel(_ string: String, size: CGFloat, minSize: CGFloat, color: CGColor, maxWidth: CGFloat,
                            kern: CGFloat = 0, heavy: Bool = true) -> CATextLayer {
        var fontSize = size
        var text = attributed(string, font: heavy ? OverlayFont.heavy(fontSize) : OverlayFont.bold(fontSize),
                              color: color, kern: kern)
        while measure(text).width > maxWidth, fontSize > minSize {
            fontSize -= 4
            text = attributed(string, font: heavy ? OverlayFont.heavy(fontSize) : OverlayFont.bold(fontSize),
                              color: color, kern: kern)
        }
        return layer(text)
    }

    static let scoreFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        formatter.usesGroupingSeparator = true
        formatter.groupingSize = 3
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    static func score(_ value: Int) -> String {
        scoreFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

// MARK: - Animation helpers

enum OverlayAnim {
    /// Keyframe animation over absolute video times. `frames` need not start at 0.
    /// Uses beginTime = AVCoreAnimationBeginTimeAtZero + firstTime (never a plain 0), fill both ways.
    static func keyframes(_ keyPath: String, _ frames: [(TimeInterval, Any)],
                          mode: CAAnimationCalculationMode = .linear) -> CAKeyframeAnimation {
        var sorted = frames.enumerated()
            .sorted { $0.element.0 == $1.element.0 ? $0.offset < $1.offset : $0.element.0 < $1.element.0 }
            .map(\.element)
        // Frames before the video start collapse onto 0 (the last of them wins). A timeOffset would also
        // work at first, but it wraps the animation round once it passes its end, showing the early values again.
        let early = sorted.filter { $0.0 <= 0 }
        if let first = early.first, let last = early.last, first.0 < 0 {
            sorted = [(0, last.1)] + sorted.filter { $0.0 > 0 }
        }
        let start = sorted.first?.0 ?? 0
        let end = sorted.last?.0 ?? 0
        let duration = max(end - start, 0.001)
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = sorted.map(\.1)
        animation.keyTimes = sorted.map { NSNumber(value: min(1, max(0, ($0.0 - start) / duration))) }
        animation.calculationMode = mode
        animation.duration = duration
        animation.beginTime = AVCoreAnimationBeginTimeAtZero + max(0, start)
        animation.fillMode = .both
        animation.isRemovedOnCompletion = false
        return animation
    }

    /// Opacity 0 → 1 at `from`, 1 → 0 at `to` (nil: stays visible to the end).
    static func visible(from: TimeInterval, to: TimeInterval?, fadeIn: TimeInterval = 0.03,
                        fadeOut: TimeInterval = 0.03) -> CAKeyframeAnimation {
        var frames: [(TimeInterval, Any)] = []
        if from <= 0 {
            frames.append((0, 1.0))
        } else {
            frames.append((from, 0.0))
            frames.append((from + fadeIn, 1.0))
        }
        if let to {
            let hold = max(to, (frames.last?.0 ?? 0))
            frames.append((hold, 1.0))
            frames.append((hold + fadeOut, 0.0))
        }
        return keyframes("opacity", frames)
    }

    static func transform(scale: CGFloat, rotation: CGFloat = 0, dy: CGFloat = 0) -> NSValue {
        var t = CATransform3DMakeTranslation(0, dy, 0)
        t = CATransform3DRotate(t, rotation, 0, 0, 1)
        t = CATransform3DScale(t, scale, scale, 1)
        return NSValue(caTransform3D: t)
    }

    /// Quick scale "bump" at time `t` (layer transform otherwise identity).
    static func bump(at t: TimeInterval, from: CGFloat = 1.35, duration: TimeInterval = 0.18) -> CAKeyframeAnimation {
        keyframes("transform.scale", [(t, from), (t + duration * 0.6, 0.94), (t + duration, 1.0)])
    }
}

// MARK: - Builder

/// Builds the whole overlay at once from a finished take (the fallback export path).
/// It feeds an OverlayComposer every verdict in order, so it draws exactly what the live recorder burns in.
struct OverlayBuilder {
    static let canvas = OverlayComposer.canvas

    let song: Song
    let log: TakeLog
    let rank: Int?
    /// Song time of the first video frame.
    let firstSongTime: TimeInterval
    /// Total video duration (including any freeze-frame tail).
    let duration: TimeInterval
    /// Video time when the end card starts.
    let endCardStart: TimeInterval

    func build() -> CALayer {
        let composer = OverlayComposer(song: song, handle: log.handle, firstSongTime: firstSongTime,
                                       endCardStart: endCardStart)
        for result in log.words.sorted(by: { $0.decidedAt < $1.decidedAt }) {
            composer.add(result)
        }
        composer.setTicks(log.ticks)
        composer.finish(log: log, rank: rank)
        return composer.root
    }

    static func appIcon(side: CGFloat) -> CALayer { OverlayComposer.appIcon(side: side) }
    static func starPath(radius r: CGFloat) -> CGPath { OverlayComposer.starPath(radius: r) }
}

// MARK: - Composer

/// The overlay as a layer tree that grows while the take runs: the static parts (scrims, wordmark, lyrics)
/// are built up front, each verdict adds its animations (`add`), the sync meter follows the score ticks
/// (`setTicks`), and the end card is added once the final score is known (`finish`).
/// Not thread-safe: use it from one queue, inside a CATransaction.
final class OverlayComposer {
    static let canvas = CGSize(width: 1080, height: 1920)

    let song: Song
    /// Song time of the first video frame.
    let firstSongTime: TimeInterval
    /// Video time when the end card starts.
    let endCardStart: TimeInterval
    let root: CALayer

    private var width: CGFloat { Self.canvas.width }
    private var height: CGFloat { Self.canvas.height }
    private let margin: CGFloat = 60
    private let handleText: String?
    /// Battle, my side: the opponent's handle. The frame is split (opponent on top, me below).
    private let rivalText: String?
    /// Battle, the opponent's side: this composer draws the top half (their words, score and verdicts).
    private let isRivalPanel: Bool
    private var isDuel: Bool { rivalText != nil || isRivalPanel }
    /// Top of the HUD, the popups' line and the bottom of the karaoke block.
    private var hudTop: CGFloat { isRivalPanel ? 70 : (isDuel ? Self.canvas.height / 2 + 60 : 96) }
    private var popupY: CGFloat { isRivalPanel ? 470 : (isDuel ? 1410 : 1060) }
    private var karaokeBottom: CGFloat { isRivalPanel ? 790 : (isDuel ? 1720 : 1490) }
    private var accent: CGColor { isRivalPanel ? OverlayPalette.cyan : OverlayPalette.pink }
    /// Running score (after the last verdict added).
    var score: Int { running }

    // Battle: the opponent's total and the tug bar along the split (my side only).
    private var rivalRunning = 0
    private var tugFill: CALayer?
    private var tugBadge: CALayer?
    private var tugShare: Double = 0.5
    private var tugTime: TimeInterval = 0
    private var tugFrames: [(TimeInterval, Any)] = [(0, 0.5)]
    private var badgeFrames: [(TimeInterval, Any)] = []

    private let live = CALayer()
    private let hudGroup = CALayer()
    private let popupGroup = CALayer()
    private var syncFill: CALayer?
    private var finished = false

    // Score: one text layer per value, each visible from its verdict until the next change.
    private var scoreRightEdge: CGFloat = 0
    private var scoreTop: CGFloat = 0
    private var running = 0
    private var currentScore: (layer: CALayer, start: TimeInterval)?

    // Combo pill: value after each verdict, visible while >= 2.
    private var comboPill: CALayer?
    private var comboSize = CGSize(width: 170, height: 70)
    private var comboValue: Int?
    private var comboText: (layer: CALayer, start: TimeInterval)?
    private var pillFrames: [(TimeInterval, Any)] = [(0, 0.0)]
    private var pillBumped = false

    // Karaoke word layers by word id.
    private struct WordParts {
        let word: LyricWord
        let root: CALayer
        let outline: CALayer
        let fill: CALayer
        let bounds: CGRect
    }
    private var words: [Int: WordParts] = [:]

    private var popupIndex = 0

    init(song: Song, handle: String, firstSongTime: TimeInterval, endCardStart: TimeInterval,
         rivalHandle: String? = nil, rivalPanel: Bool = false) {
        isRivalPanel = rivalPanel
        self.song = song
        self.firstSongTime = firstSongTime
        self.endCardStart = endCardStart
        handleText = Self.atHandle(handle)
        rivalText = rivalHandle.map { Self.atHandle($0) ?? "@adversar" }

        root = CALayer()
        root.frame = CGRect(origin: .zero, size: Self.canvas)
        root.isGeometryFlipped = true
        root.masksToBounds = true

        live.frame = root.bounds
        live.addSublayer(scrims())
        live.addSublayer(karaoke())
        hudGroup.frame = root.bounds
        buildHud()
        if rivalText != nil { buildDuelHud() }
        live.addSublayer(hudGroup)
        popupGroup.frame = root.bounds
        live.addSublayer(popupGroup)
        live.add(OverlayAnim.keyframes("opacity", [(endCardStart, 1.0), (endCardStart + 0.3, 0.0)]), forKey: "endFade")
        root.addSublayer(live)
        Self.drawText(in: root)
    }

    private func vt(_ songTime: TimeInterval) -> TimeInterval { songTime - firstSongTime }

    private static func atHandle(_ handle: String) -> String? {
        let trimmed = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : (trimmed.hasPrefix("@") ? trimmed : "@" + trimmed)
    }

    /// Adds one verdict. Call in verdict order (increasing decidedAt).
    func add(_ result: WordResult) {
        let t = vt(result.decidedAt)
        if result.points != 0 { addScore(running + result.points, at: t) }
        updateCombo(result.combo, at: t)
        if let parts = words[result.wordId] { applyVerdict(result, to: parts) }
        addPopup(result, at: t)
    }

    /// Replaces the sync meter curve with these ticks.
    func setTicks(_ ticks: [ScoreTick]) {
        guard let fill = syncFill else { return }
        let sorted = ticks.sorted { $0.t < $1.t }
        if sorted.isEmpty {
            fill.removeAnimation(forKey: "sync")
            fill.transform = CATransform3DMakeScale(0.001, 1, 1)
        } else {
            let frames: [(TimeInterval, Any)] = sorted.map { (vt($0.t), max(0.001, min(1, $0.sync))) }
            fill.add(OverlayAnim.keyframes("transform.scale.x", frames), forKey: "sync")
        }
    }

    /// Adds the end card (final score, rank, call to action). Only the first call counts.
    func finish(log: TakeLog, rank: Int?) {
        guard !finished else { return }
        finished = true
        let card = endCard(log: log, rank: rank)
        root.addSublayer(card)
        Self.drawText(in: card)
    }

    /// The overlay tree is never attached to a window, so nothing triggers CATextLayer drawing.
    /// Draw every text layer (masks included) now, so the export renders real glyphs.
    static func drawText(in layer: CALayer) {
        if layer is CATextLayer {
            layer.setNeedsDisplay()
            layer.displayIfNeeded()
        }
        if let mask = layer.mask { drawText(in: mask) }
        layer.sublayers?.forEach { drawText(in: $0) }
    }

    // MARK: Scrims

    private func scrims() -> CALayer {
        let group = CALayer()
        group.frame = CGRect(origin: .zero, size: Self.canvas)
        if isDuel {
            // Top of the half for the HUD, bottom of it for the karaoke.
            let halfTop: CGFloat = isRivalPanel ? 0 : Self.canvas.height / 2
            let shade = CAGradientLayer()
            shade.frame = CGRect(x: 0, y: halfTop, width: width, height: 380)
            shade.colors = [OverlayPalette.shade(0.6), OverlayPalette.shade(0)]
            shade.startPoint = CGPoint(x: 0.5, y: 0)
            shade.endPoint = CGPoint(x: 0.5, y: 1)
            group.addSublayer(shade)
            let bottomTop = halfTop + 460
            let bottom = CAGradientLayer()
            bottom.frame = CGRect(x: 0, y: bottomTop, width: width, height: Self.canvas.height / 2 - 460)
            bottom.colors = [OverlayPalette.shade(0), OverlayPalette.shade(0.55), OverlayPalette.shade(0.85)]
            bottom.locations = [0, 0.35, 1]
            bottom.startPoint = CGPoint(x: 0.5, y: 0)
            bottom.endPoint = CGPoint(x: 0.5, y: 1)
            group.addSublayer(bottom)
            return group
        }

        let top = CAGradientLayer()
        top.frame = CGRect(x: 0, y: 0, width: width, height: 440)
        top.colors = [OverlayPalette.shade(0.6), OverlayPalette.shade(0)]
        top.startPoint = CGPoint(x: 0.5, y: 0)
        top.endPoint = CGPoint(x: 0.5, y: 1)
        group.addSublayer(top)

        let bottom = CAGradientLayer()
        bottom.frame = CGRect(x: 0, y: 1020, width: width, height: height - 1020)
        bottom.colors = [OverlayPalette.shade(0), OverlayPalette.shade(0.55), OverlayPalette.shade(0.85)]
        bottom.locations = [0, 0.35, 1]
        bottom.startPoint = CGPoint(x: 0.5, y: 0)
        bottom.endPoint = CGPoint(x: 0.5, y: 1)
        group.addSublayer(bottom)
        return group
    }

    // MARK: HUD (top)

    private func buildHud() {
        let group = hudGroup

        // Left column: wordmark and handle.
        let wordmark = OverlayText.layer(OverlayText.attributed("BUZELETALE", font: OverlayFont.heavy(34),
                                                                color: OverlayPalette.pink, kern: 5))
        wordmark.frame.origin = CGPoint(x: margin, y: hudTop)
        if !isRivalPanel { group.addSublayer(wordmark) }

        if let handle = handleText {
            let label = OverlayText.fittedLabel(handle, size: 46, minSize: 28,
                                                color: isDuel ? accent : OverlayPalette.white, maxWidth: 560)
            label.frame.origin = CGPoint(x: margin, y: isRivalPanel ? hudTop + 20 : wordmark.frame.maxY + 2)
            group.addSublayer(label)
        }

        // Right column: SCOR label, score, sync meter, combo.
        let right = width - margin
        let scoreLabel = OverlayText.layer(OverlayText.attributed("SCOR", font: OverlayFont.heavy(26),
                                                                  color: OverlayPalette.secondary, kern: 3))
        scoreLabel.frame.origin = CGPoint(x: right - scoreLabel.bounds.width, y: hudTop)
        group.addSublayer(scoreLabel)

        scoreRightEdge = right
        scoreTop = scoreLabel.frame.maxY - 8
        let zero = scoreLayer(0)
        zero.add(OverlayAnim.visible(from: 0, to: nil, fadeIn: 0.01, fadeOut: 0.01), forKey: "window")
        group.addSublayer(zero)
        currentScore = (zero, 0)
        // Every score layer has the same height, so the meter can sit under the first one.
        let scoreBottom = max(scoreTop, zero.frame.maxY)

        let meterTop = scoreBottom + 6
        group.addSublayer(syncMeter(frame: CGRect(x: right - 320, y: meterTop, width: 320, height: 16)))

        let pill = CALayer()
        pill.frame = CGRect(x: right - comboSize.width, y: meterTop + 34, width: comboSize.width, height: comboSize.height)
        pill.cornerRadius = comboSize.height / 2
        pill.backgroundColor = accent
        pill.opacity = 0
        pill.add(OverlayAnim.keyframes("opacity", pillFrames), forKey: "visible")
        group.addSublayer(pill)
        comboPill = pill
    }

    private func scoreLayer(_ value: Int) -> CATextLayer {
        let text = OverlayText.layer(OverlayText.attributed(OverlayText.score(value), font: OverlayFont.heavy(96),
                                                            color: OverlayPalette.white))
        text.anchorPoint = CGPoint(x: 1, y: 0.5)
        text.frame.origin = CGPoint(x: scoreRightEdge - text.bounds.width, y: scoreTop)
        text.opacity = 0
        text.shadowColor = accent
        text.shadowOpacity = 0.6
        text.shadowRadius = 14
        text.shadowOffset = .zero
        return text
    }

    private func addScore(_ value: Int, at t: TimeInterval) {
        running = value
        if isDuel { updateTug(at: t) }
        if let current = currentScore {
            if t <= 0 {
                current.layer.removeFromSuperlayer() // replaced before the video starts
            } else {
                current.layer.add(OverlayAnim.visible(from: current.start, to: t, fadeIn: 0.01, fadeOut: 0.01),
                                  forKey: "window")
            }
        }
        let text = scoreLayer(value)
        let from = max(0, t)
        text.add(OverlayAnim.visible(from: from, to: nil, fadeIn: 0.01, fadeOut: 0.01), forKey: "window")
        if t > 0 { text.add(OverlayAnim.bump(at: t, from: 1.18), forKey: "bump") }
        hudGroup.addSublayer(text)
        Self.drawText(in: text)
        currentScore = (text, from)
    }

    private func syncMeter(frame: CGRect) -> CALayer {
        let track = CALayer()
        track.frame = frame
        track.cornerRadius = frame.height / 2
        track.backgroundColor = CGColor(red: 1, green: 1, blue: 1, alpha: 0.18)
        track.masksToBounds = true

        let fill = CAGradientLayer()
        fill.colors = [accent, OverlayPalette.lime]
        fill.startPoint = CGPoint(x: 0, y: 0.5)
        fill.endPoint = CGPoint(x: 1, y: 0.5)
        fill.anchorPoint = CGPoint(x: 0, y: 0.5)
        fill.frame = track.bounds
        fill.cornerRadius = frame.height / 2
        fill.transform = CATransform3DMakeScale(0.001, 1, 1)
        track.addSublayer(fill)
        syncFill = fill
        return track
    }

    private func updateCombo(_ combo: Int, at t: TimeInterval) {
        guard let pill = comboPill, comboValue != combo else { return }
        comboValue = combo

        if let previous = comboText {
            if t <= 0 {
                previous.layer.removeFromSuperlayer()
            } else {
                previous.layer.add(OverlayAnim.visible(from: previous.start, to: t, fadeIn: 0.01, fadeOut: 0.01),
                                   forKey: "window")
            }
            comboText = nil
        }

        let on = combo >= 2
        pillFrames.append((max(0, t), pillFrames.last?.1 ?? 0.0))
        pillFrames.append((max(0, t) + 0.02, on ? 1.0 : 0.0))
        pill.add(OverlayAnim.keyframes("opacity", pillFrames), forKey: "visible")
        if on, !pillBumped {
            pillBumped = true
            if t > 0 { pill.add(OverlayAnim.bump(at: t, from: 1.3, duration: 0.25), forKey: "bump") }
        }
        guard on else { return }

        let size = comboSize
        let text = OverlayText.layer(OverlayText.attributed("x\(combo)", font: OverlayFont.heavy(48),
                                                            color: OverlayPalette.white, alignment: .center),
                                     maxWidth: size.width, wrapped: true)
        text.frame = CGRect(x: 0, y: (size.height - text.bounds.height) / 2, width: size.width,
                            height: text.bounds.height)
        text.opacity = 0
        text.add(OverlayAnim.visible(from: t, to: nil, fadeIn: 0.01, fadeOut: 0.01), forKey: "window")
        if t > 0 { text.add(OverlayAnim.bump(at: t, from: 1.45), forKey: "bump") }
        pill.addSublayer(text)
        Self.drawText(in: text)
        comboText = (text, t)
    }

    // MARK: Karaoke (bottom)

    private func karaoke() -> CALayer {
        let group = CALayer()
        group.frame = CGRect(origin: .zero, size: Self.canvas)

        let lines = song.takeLines.sorted { $0.start < $1.start }
        guard !lines.isEmpty else { return group }

        // Visibility windows: [start - 0.3, end + 0.3], trimmed so two lines never overlap.
        var windows: [(show: TimeInterval, hide: TimeInterval)] = []
        for (index, line) in lines.enumerated() {
            var show = vt(line.start) - 0.3
            if let previous = windows.last { show = max(show, previous.hide) }
            var hide = vt(line.end) + 0.3
            if index + 1 < lines.count {
                let nextStart = vt(lines[index + 1].start)
                hide = min(hide, max(nextStart - 0.3, (vt(line.end) + nextStart) / 2))
            }
            hide = max(hide, show + 0.1)
            windows.append((show, hide))
        }

        let font = OverlayFont.heavy(74)
        let rowHeight: CGFloat = 90
        let maxRowWidth = width - 2 * 70
        let blockBottom = karaokeBottom
        let space: CGFloat = 20 // trailing spaces measure as zero width, so use a fixed gap

        for (index, line) in lines.enumerated() {
            let window = windows[index]
            if window.hide <= 0 || window.show >= endCardStart { continue }

            let container = CALayer()
            container.frame = group.bounds
            container.opacity = 0
            container.shadowColor = OverlayPalette.black
            container.shadowOpacity = 0.85
            container.shadowRadius = 8
            container.shadowOffset = .zero

            // Lay out words in rows.
            struct Item { let word: LyricWord; let text: NSAttributedString; let size: CGSize }
            var rows: [[Item]] = [[]]
            var rowWidth: CGFloat = 0
            for word in line.words {
                let text = OverlayText.attributed(word.text, font: font, color: OverlayPalette.white)
                let size = OverlayText.measure(text)
                let needed = rows[rows.count - 1].isEmpty ? size.width : rowWidth + space + size.width
                if needed > maxRowWidth, !rows[rows.count - 1].isEmpty {
                    rows.append([])
                    rowWidth = size.width
                } else {
                    rowWidth = needed
                }
                rows[rows.count - 1].append(Item(word: word, text: text, size: size))
            }

            let blockTop = blockBottom - CGFloat(rows.count) * rowHeight
            for (rowIndex, row) in rows.enumerated() {
                let total = row.reduce(0) { $0 + $1.size.width } + space * CGFloat(max(0, row.count - 1))
                var x = (width - total) / 2
                let y = blockTop + CGFloat(rowIndex) * rowHeight + (rowHeight - (row.first?.size.height ?? 0)) / 2
                for item in row {
                    let parts = wordLayer(item.word, text: item.text,
                                          frame: CGRect(origin: CGPoint(x: x, y: y), size: item.size))
                    words[item.word.id] = parts
                    container.addSublayer(parts.root)
                    x += item.size.width + space
                }
            }

            // Next line preview, small and dim, under the current one.
            if index + 1 < lines.count {
                let preview = OverlayText.layer(
                    OverlayText.attributed(lines[index + 1].text, font: OverlayFont.heavy(42),
                                           color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.5), alignment: .center),
                    maxWidth: maxRowWidth, wrapped: true)
                preview.frame.origin = CGPoint(x: (width - maxRowWidth) / 2, y: blockBottom + 18)
                container.addSublayer(preview)
            }

            container.add(OverlayAnim.visible(from: window.show, to: window.hide, fadeIn: 0.12, fadeOut: 0.12),
                          forKey: "window")
            group.addSublayer(container)
        }
        return group
    }

    private func glowFrames(for word: LyricWord) -> [(TimeInterval, Any)] {
        let start = vt(word.start)
        return [(start, 0.0), (start + 0.08, 0.5)]
    }

    /// One lyric word, matching the live view:
    /// - while it is sung only the letter OUTLINES sweep in (cyan); the fill stays white,
    /// - the verdict (applyVerdict) colors the whole word at once (OverlayPalette.color(for:)): PERFECT green
    ///   with a big pop, a soft glow and sparkles, BUN yellow-green with a small pop, APROAPE yellow-orange,
    ///   RATAT orange-red.
    /// Colors sit on plain layers masked by text so they can be keyframed reliably.
    private func wordLayer(_ word: LyricWord, text: NSAttributedString, frame: CGRect) -> WordParts {
        let root = CALayer()
        root.frame = frame
        let bounds = root.bounds
        // Outline: stroke-only text, padded so the stroke is not clipped, revealed by a growing sweep mask.
        let pad: CGFloat = 10
        let padded = bounds.insetBy(dx: -pad, dy: -pad)
        let stroke = NSMutableAttributedString(attributedString: text)
        stroke.addAttributes([
            NSAttributedString.Key(kCTStrokeWidthAttributeName as String): 12,
            NSAttributedString.Key(kCTStrokeColorAttributeName as String): OverlayPalette.white,
        ], range: NSRange(location: 0, length: stroke.length))

        let sweep = CALayer()
        sweep.frame = padded
        let sweepMask = CALayer()
        sweepMask.backgroundColor = OverlayPalette.black
        sweepMask.anchorPoint = CGPoint(x: 0, y: 0.5)
        sweepMask.bounds = CGRect(origin: .zero, size: padded.size)
        sweepMask.position = CGPoint(x: 0, y: padded.height / 2)
        // Same per-letter sweep as the live view (LyricWord.sweepPoints), so held vowels hold the cursor here too.
        let sweepFrames: [(TimeInterval, Any)] = word.sweepPoints.map { (vt($0.0), max(0.0001, $0.1)) }
        sweepMask.add(OverlayAnim.keyframes("transform.scale.x", sweepFrames), forKey: "sweep")
        sweep.mask = sweepMask

        let outline = CALayer()
        outline.frame = CGRect(origin: .zero, size: padded.size)
        outline.backgroundColor = OverlayPalette.cyan
        outline.mask = textMask(stroke, frame: CGRect(x: pad, y: pad, width: bounds.width, height: bounds.height))
        sweep.addSublayer(outline)
        root.addSublayer(sweep)

        // Fill: white until the verdict, then the verdict color.
        let fill = CALayer()
        fill.frame = bounds
        fill.backgroundColor = OverlayPalette.lyricWhite
        fill.mask = textMask(text, frame: bounds)
        root.addSublayer(fill)

        // Glow: cyan while sung, then the neon verdict color.
        root.shadowOffset = .zero
        root.shadowRadius = 16
        root.shadowColor = OverlayPalette.cyan
        root.add(OverlayAnim.keyframes("shadowOpacity", glowFrames(for: word)), forKey: "glow")

        return WordParts(word: word, root: root, outline: outline, fill: fill, bounds: bounds)
    }

    private func applyVerdict(_ result: WordResult, to parts: WordParts) {
        let start = vt(parts.word.start)
        let decided = max(vt(result.decidedAt), start + 0.06)
        let judgement = result.judgement
        let color = OverlayPalette.color(for: judgement)

        // A thin dark edge keeps the colored word readable.
        parts.outline.add(OverlayAnim.keyframes("backgroundColor",
                                                [(decided - 0.001, OverlayPalette.cyan), (decided, OverlayPalette.shade(0.3))]),
                          forKey: "edge")
        parts.fill.add(OverlayAnim.keyframes("backgroundColor",
                                             [(decided - 0.001, OverlayPalette.lyricWhite), (decided, color)]),
                       forKey: "color")

        let strength: Double
        switch judgement {
        case .perfect: strength = 0.6
        case .good: strength = 0.45
        case .almost: strength = 0.3
        case .miss: strength = 0
        }
        var glow = glowFrames(for: parts.word)
        glow.append((decided - 0.001, 0.5))
        glow.append((decided, strength))
        parts.root.add(OverlayAnim.keyframes("shadowColor", [(decided - 0.001, OverlayPalette.cyan), (decided, color)]),
                       forKey: "glowColor")
        parts.root.add(OverlayAnim.keyframes("shadowOpacity", glow), forKey: "glow")

        // Pop on the verdict: big for PERFECT, small for BUN, none for RATAT.
        let swell: Double = judgement == .perfect ? 1.32 : (judgement == .good ? 1.1 : 1.0)
        if swell > 1 {
            parts.root.add(OverlayAnim.keyframes("transform.scale",
                                                 [(decided, 1.0), (decided + 0.11, swell), (decided + 0.32, 1.0)]),
                           forKey: "pop")
        }

        if judgement == .perfect {
            for star in sparkles(seed: parts.word.id, bounds: parts.bounds, at: decided) { parts.root.addSublayer(star) }
        }
    }

    private func textMask(_ text: NSAttributedString, frame: CGRect) -> CATextLayer {
        let mask = CATextLayer()
        mask.string = text
        mask.contentsScale = 2
        mask.frame = frame
        return mask
    }

    /// Sparkle burst around a PERFECT word, then three stars that keep twinkling while the line shows.
    private func sparkles(seed: Int, bounds: CGRect, at decided: TimeInterval) -> [CALayer] {
        var rng = SeededRandom(seed: UInt64(truncatingIfNeeded: seed &* 7919 &+ 17))
        let colors = [OverlayPalette.white, OverlayPalette.perfectGreen]
        var stars: [CALayer] = []
        for i in 0..<7 {
            let p = CGPoint(x: bounds.width * (-0.05 + 1.1 * CGFloat(rng.next())),
                            y: bounds.height * (-0.1 + 1.2 * CGFloat(rng.next())))
            let out = CGPoint(x: (p.x - bounds.midX) * 0.35, y: (p.y - bounds.midY) * 0.5)
            let r: CGFloat = 13
            let star = CAShapeLayer()
            star.bounds = CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)
            star.position = p
            star.path = Self.starPath(radius: r)
            star.fillColor = colors[i % colors.count]
            star.opacity = 0
            let burst = 0.75
            star.add(OverlayAnim.keyframes("opacity", [(decided - 0.001, 0.0), (decided, 1.0), (decided + burst, 0.0)]),
                     forKey: "burst")
            star.add(OverlayAnim.keyframes("transform.scale", [(decided, 0.2), (decided + 0.3, 1.2), (decided + burst, 0.6)]),
                     forKey: "grow")
            // Separate x/y keyframes: NSValue(cgPoint:) is UIKit-only and this file also builds on macOS.
            star.add(OverlayAnim.keyframes("position.x", [(decided, p.x), (decided + burst, p.x + out.x)]), forKey: "flyX")
            star.add(OverlayAnim.keyframes("position.y", [(decided, p.y), (decided + burst, p.y + out.y)]), forKey: "flyY")
            if i < 3 {
                // Twinkle: added after the burst, so it wins once it starts.
                let twinkle = CAKeyframeAnimation(keyPath: "opacity")
                twinkle.values = [0.0, 0.9, 0.0, 0.0]
                twinkle.keyTimes = [0, 0.15, 0.3, 1]
                twinkle.duration = 1.6 + Double(i) * 0.3
                twinkle.repeatCount = .greatestFiniteMagnitude
                twinkle.beginTime = AVCoreAnimationBeginTimeAtZero + max(decided + burst + 0.1 + Double(i) * 0.4, 0.001)
                twinkle.isRemovedOnCompletion = false
                star.add(twinkle, forKey: "twinkle")
                let settle = CAKeyframeAnimation(keyPath: "transform.scale")
                settle.values = [0.45]
                settle.duration = 1
                settle.beginTime = twinkle.beginTime
                settle.fillMode = .forwards
                settle.isRemovedOnCompletion = false
                star.add(settle, forKey: "settle")
            }
            stars.append(star)
        }
        return stars
    }

    /// Four-point star centered on (0, 0).
    static func starPath(radius r: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let c = CGPoint.zero
        path.move(to: CGPoint(x: 0, y: -r))
        path.addQuadCurve(to: CGPoint(x: r, y: 0), control: c)
        path.addQuadCurve(to: CGPoint(x: 0, y: r), control: c)
        path.addQuadCurve(to: CGPoint(x: -r, y: 0), control: c)
        path.addQuadCurve(to: CGPoint(x: 0, y: -r), control: c)
        path.closeSubpath()
        return path
    }


    // MARK: Pop-ups

    private func addPopup(_ result: WordResult, at t: TimeInterval) {
        let index = popupIndex
        popupIndex += 1
        let life: TimeInterval = 0.8
        if t + life <= 0 || t >= endCardStart { return }

        let color = OverlayPalette.color(for: result.judgement)
        let text = OverlayText.attributed(result.judgement.label, font: OverlayFont.heavy(80), color: color,
                                          alignment: .center)
        if result.points > 0 {
            text.append(OverlayText.attributed("\n+\(OverlayText.score(result.points))", font: OverlayFont.heavy(54),
                                               color: OverlayPalette.white, alignment: .center, lineHeightMultiple: 0.9))
        }
        let layer = OverlayText.layer(text, maxWidth: 600, wrapped: true)

        // Deterministic pseudo-random jitter and tilt, alternating sides.
        let seed = Double(result.wordId) * 12.9898 + Double(index) * 78.233
        let r1 = (sin(seed) * 43758.5453).truncatingRemainder(dividingBy: 1)
        let r2 = (sin(seed * 1.7) * 24634.6345).truncatingRemainder(dividingBy: 1)
        let side: CGFloat = index % 2 == 0 ? -1 : 1
        let x = width / 2 + side * 235 + CGFloat(r1) * 30
        let y: CGFloat = popupY + CGFloat(r2) * 40
        let tilt = (side * 5 + CGFloat(r2) * 4) * .pi / 180

        layer.position = CGPoint(x: x, y: y)
        layer.opacity = 0
        layer.shadowColor = OverlayPalette.black
        layer.shadowOpacity = 0.7
        layer.shadowRadius = 10
        layer.shadowOffset = .zero

        layer.add(OverlayAnim.keyframes("opacity", [(t, 0.0), (t + 0.06, 1.0), (t + 0.6, 1.0), (t + life, 0.0)]),
                  forKey: "opacity")
        layer.add(OverlayAnim.keyframes("transform", [
            (t, OverlayAnim.transform(scale: 0.4, rotation: tilt)),
            (t + 0.12, OverlayAnim.transform(scale: 1.15, rotation: tilt)),
            (t + 0.22, OverlayAnim.transform(scale: 1.0, rotation: tilt)),
            (t + life, OverlayAnim.transform(scale: 1.0, rotation: tilt, dy: -50)),
        ]), forKey: "spring")
        popupGroup.addSublayer(layer)
        Self.drawText(in: layer)
    }

    // MARK: Battle

    /// The tug bar with the VS badge on the split (the opponent's half has its own composer).
    private func buildDuelHud() {
        let group = hudGroup
        let mid = height / 2
        let barHeight: CGFloat = 14
        let bar = CALayer()
        bar.frame = CGRect(x: 0, y: mid - barHeight / 2, width: width, height: barHeight)
        bar.backgroundColor = OverlayPalette.cyan
        let fill = CALayer()
        fill.anchorPoint = CGPoint(x: 1, y: 0.5)
        fill.bounds = CGRect(x: 0, y: 0, width: width, height: barHeight)
        fill.position = CGPoint(x: width, y: barHeight / 2)
        fill.backgroundColor = OverlayPalette.pink
        fill.transform = CATransform3DMakeScale(0.5, 1, 1)
        bar.addSublayer(fill)
        group.addSublayer(bar)
        tugFill = fill

        let badge = CALayer()
        badge.bounds = CGRect(x: 0, y: 0, width: 108, height: 108)
        badge.cornerRadius = 54
        badge.backgroundColor = OverlayPalette.lime
        badge.borderColor = OverlayPalette.black
        badge.borderWidth = 8
        badge.position = CGPoint(x: width / 2, y: mid)
        let vs = OverlayText.layer(OverlayText.attributed("VS", font: OverlayFont.heavy(42), color: OverlayPalette.black))
        vs.position = CGPoint(x: 54, y: 54)
        badge.addSublayer(vs)
        group.addSublayer(badge)
        tugBadge = badge
        badgeFrames = [(0, width / 2)]
    }

    /// The opponent's running score at this song time, for the tug bar. Call in time order.
    func setRivalScore(_ value: Int, at songTime: TimeInterval) {
        guard rivalText != nil, value != rivalRunning else { return }
        rivalRunning = value
        updateTug(at: vt(songTime))
    }

    /// Slides the tug bar to the current share of the two scores.
    private func updateTug(at t: TimeInterval) {
        guard let fill = tugFill, let badge = tugBadge else { return }
        let share = min(0.9, max(0.1, Double(running + 400) / Double(running + rivalRunning + 800)))
        guard abs(share - tugShare) > 0.001 else { return }
        let start = max(t, tugTime)
        tugFrames.append((start, tugShare))
        tugFrames.append((start + 0.3, share))
        badgeFrames.append((start, width * CGFloat(1 - tugShare)))
        badgeFrames.append((start + 0.3, width * CGFloat(1 - share)))
        tugShare = share
        tugTime = start + 0.3
        fill.add(OverlayAnim.keyframes("transform.scale.x", tugFrames), forKey: "tug")
        badge.add(OverlayAnim.keyframes("position.x", badgeFrames), forKey: "tug")
    }

    /// Battle end card: winner, both final scores, call to action. Only the first finish counts.
    func finishDuel(log: TakeLog, rivalScore: Int) {
        guard !finished else { return }
        finished = true
        let card = duelEndCard(myScore: log.finalScore, rivalScore: rivalScore)
        root.addSublayer(card)
        Self.drawText(in: card)
    }

    private func duelEndCard(myScore: Int, rivalScore: Int) -> CALayer {
        let group = CALayer()
        group.frame = CGRect(origin: .zero, size: Self.canvas)
        group.opacity = 0
        group.add(OverlayAnim.visible(from: endCardStart, to: nil, fadeIn: 0.4), forKey: "fadeIn")

        let dim = CALayer()
        dim.frame = group.bounds
        dim.backgroundColor = OverlayPalette.shade(0.78)
        group.addSublayer(dim)

        let content = CALayer()
        content.frame = group.bounds
        group.addSublayer(content)
        content.add(OverlayAnim.keyframes("transform.scale", [
            (endCardStart, 0.7), (endCardStart + 0.3, 1.05), (endCardStart + 0.45, 1.0),
        ]), forKey: "pop")

        let me = handleText ?? "@eu", them = rivalText ?? "@adversar"
        let gold = OverlayPalette.hex("#FFD23D")
        let tie = myScore == rivalScore
        let won = myScore > rivalScore
        let maxWidth = width - 2 * margin
        func center(_ layer: CALayer, top: CGFloat) {
            layer.frame.origin = CGPoint(x: width / 2 - layer.bounds.width / 2, y: top)
            content.addSublayer(layer)
        }

        let wordmark = OverlayText.layer(OverlayText.attributed("DUEL BUZELETALE", font: OverlayFont.heavy(36),
                                                                color: OverlayPalette.pink, kern: 6))
        center(wordmark, top: 360)

        var y: CGFloat = 450
        if !tie, let crown = Self.crownImage(color: gold) {
            let layer = CALayer()
            layer.contents = crown
            layer.contentsGravity = .resizeAspect
            layer.bounds = CGRect(x: 0, y: 0, width: 230, height: 190)
            center(layer, top: y)
            layer.add(OverlayAnim.keyframes("transform.rotation.z", [
                (endCardStart + 0.3, -0.12), (endCardStart + 0.5, 0.1), (endCardStart + 0.7, 0.0),
            ]), forKey: "wiggle")
            y = layer.frame.maxY + 20
        }
        let title = OverlayText.fittedLabel(tie ? "EGALITATE!" : (won ? me : them), size: 120, minSize: 60,
                                            color: tie ? OverlayPalette.lime : gold, maxWidth: maxWidth)
        title.shadowColor = tie ? OverlayPalette.lime : gold
        title.shadowOpacity = 0.7
        title.shadowRadius = 28
        title.shadowOffset = .zero
        center(title, top: y)
        y = title.frame.maxY + 6
        if !tie {
            let sub = OverlayText.layer(OverlayText.attributed("CÂȘTIGĂ DUELUL!", font: OverlayFont.heavy(66),
                                                               color: OverlayPalette.white))
            center(sub, top: y)
            y = sub.frame.maxY
        }

        // Both scores, winner first.
        let rows = [(me, myScore, OverlayPalette.pink), (them, rivalScore, OverlayPalette.cyan)]
            .sorted { $0.1 > $1.1 }
        y += 60
        for (index, row) in rows.enumerated() {
            let name = OverlayText.fittedLabel(row.0, size: 52, minSize: 30, color: OverlayPalette.white, maxWidth: 520)
            let score = OverlayText.layer(OverlayText.attributed(OverlayText.score(row.1), font: OverlayFont.heavy(76),
                                                                 color: row.2))
            let rowHeight = max(name.bounds.height, score.bounds.height)
            name.frame.origin = CGPoint(x: 130, y: y + (rowHeight - name.bounds.height) / 2)
            score.frame.origin = CGPoint(x: width - 130 - score.bounds.width, y: y + (rowHeight - score.bounds.height) / 2)
            content.addSublayer(name)
            content.addSublayer(score)
            y += rowHeight
            if index == 0 {
                let line = CALayer()
                line.frame = CGRect(x: 130, y: y + 14, width: width - 260, height: 3)
                line.backgroundColor = OverlayPalette.hex("#FFFFFF", alpha: 0.25)
                content.addSublayer(line)
                y += 30
            }
        }

        // Call to action: a duel invite, then the app icon and its name.
        let cta = OverlayText.layer(OverlayText.attributed("Provoacă-ți prietenii pe", font: OverlayFont.heavy(50),
                                                           color: OverlayPalette.white))
        center(cta, top: max(y + 90, 1240))
        let icon = Self.appIcon(side: 190)
        center(icon, top: cta.frame.maxY + 28)
        icon.add(OverlayAnim.bump(at: endCardStart + 0.6, from: 0.8, duration: 0.3), forKey: "bump")
        let name = OverlayText.layer(OverlayText.attributed("BuzeleTale", font: OverlayFont.bold(40),
                                                            color: OverlayPalette.white))
        center(name, top: icon.frame.maxY + 12)
        return group
    }

    private static func crownImage(color: CGColor) -> CGImage? {
        #if canImport(UIKit)
        let config = UIImage.SymbolConfiguration(pointSize: 170, weight: .black)
        guard let symbol = UIImage(systemName: "crown.fill", withConfiguration: config)?
            .withTintColor(UIColor(cgColor: color), renderingMode: .alwaysOriginal) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: symbol.size, format: format).image { _ in symbol.draw(at: .zero) }.cgImage
        #else
        return nil
        #endif
    }

    // MARK: End card

    private func endCard(log: TakeLog, rank: Int?) -> CALayer {
        let group = CALayer()
        group.frame = CGRect(origin: .zero, size: Self.canvas)
        group.opacity = 0
        group.add(OverlayAnim.visible(from: endCardStart, to: nil, fadeIn: 0.4), forKey: "fadeIn")

        let dim = CALayer()
        dim.frame = group.bounds
        dim.backgroundColor = OverlayPalette.shade(0.74)
        group.addSublayer(dim)

        let centerX = width / 2
        let maxWidth = width - 2 * margin
        func center(_ layer: CALayer, top: CGFloat) {
            layer.frame.origin = CGPoint(x: centerX - layer.bounds.width / 2, y: top)
            group.addSublayer(layer)
        }

        let wordmark = OverlayText.layer(OverlayText.attributed("BUZELETALE", font: OverlayFont.heavy(40),
                                                                color: OverlayPalette.pink, kern: 8))
        center(wordmark, top: 500)

        let score = OverlayText.fittedLabel(OverlayText.score(log.finalScore), size: 220, minSize: 120,
                                            color: OverlayPalette.white, maxWidth: maxWidth)
        score.shadowColor = OverlayPalette.pink
        score.shadowOpacity = 0.9
        score.shadowRadius = 30
        score.shadowOffset = .zero
        center(score, top: 580)
        score.add(OverlayAnim.keyframes("transform.scale", [
            (endCardStart, 0.6), (endCardStart + 0.25, 1.08), (endCardStart + 0.4, 1.0),
        ]), forKey: "pop")

        let rankString = rank.map { "#\($0) pe \(song.title)" } ?? "SCOR FINAL"
        let rankLabel = OverlayText.fittedLabel(rankString, size: 66, minSize: 34, color: OverlayPalette.lime,
                                                maxWidth: maxWidth)
        center(rankLabel, top: score.frame.maxY + 10)

        let accuracy = Int((log.accuracy * 100).rounded())
        let stats = OverlayText.fittedLabel("\(accuracy)% · combo max x\(log.maxCombo)", size: 46, minSize: 28,
                                            color: OverlayPalette.secondary, maxWidth: maxWidth, heavy: false)
        center(stats, top: rankLabel.frame.maxY + 18)

        var bottom = stats.frame.maxY
        if let handle = handleText {
            let handleLabel = OverlayText.fittedLabel(handle, size: 54, minSize: 30, color: OverlayPalette.cyan,
                                                      maxWidth: maxWidth)
            center(handleLabel, top: bottom + 26)
            bottom = handleLabel.frame.maxY
        }

        // Call to action: "Poți mai bine? Hai pe", then a home-screen style app icon and its name.
        let cta = CALayer()
        let ctaText = OverlayText.layer(OverlayText.attributed("Poți mai bine? Hai pe", font: OverlayFont.heavy(52),
                                                               color: OverlayPalette.white))
        let icon = Self.appIcon(side: 220)
        let appName = OverlayText.layer(OverlayText.attributed("BuzeleTale", font: OverlayFont.bold(40),
                                                               color: OverlayPalette.white))
        let ctaWidth = max(ctaText.bounds.width, icon.bounds.width, appName.bounds.width)
        func stack(_ layer: CALayer, top: CGFloat) {
            layer.frame.origin = CGPoint(x: (ctaWidth - layer.bounds.width) / 2, y: top)
            cta.addSublayer(layer)
        }
        stack(ctaText, top: 0)
        stack(icon, top: ctaText.frame.maxY + 30)
        stack(appName, top: icon.frame.maxY + 14)
        cta.bounds = CGRect(x: 0, y: 0, width: ctaWidth, height: appName.frame.maxY)
        center(cta, top: max(bottom + 80, 1180))
        cta.add(OverlayAnim.bump(at: endCardStart + 0.6, from: 0.8, duration: 0.3), forKey: "bump")
        return group
    }

    /// A made-up iOS app icon: pink-to-violet squircle with white lips.
    static func appIcon(side: CGFloat) -> CALayer {
        let icon = CAGradientLayer()
        icon.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        icon.colors = [OverlayPalette.hex("#FF2D6F"), OverlayPalette.hex("#8A2BE2")]
        icon.startPoint = CGPoint(x: 0, y: 0)
        icon.endPoint = CGPoint(x: 1, y: 1)
        icon.cornerRadius = side * 0.225
        icon.cornerCurve = .continuous
        icon.masksToBounds = true

        // Lips drawn in a 120x84 box (y down, like the rest of the overlay), scaled to the icon.
        let upper = CGMutablePath()
        upper.move(to: CGPoint(x: 0, y: 40))
        upper.addCurve(to: CGPoint(x: 44, y: 8), control1: CGPoint(x: 14, y: 24), control2: CGPoint(x: 28, y: 4))
        upper.addCurve(to: CGPoint(x: 60, y: 17), control1: CGPoint(x: 52, y: 10), control2: CGPoint(x: 56, y: 13))
        upper.addCurve(to: CGPoint(x: 76, y: 8), control1: CGPoint(x: 64, y: 13), control2: CGPoint(x: 68, y: 10))
        upper.addCurve(to: CGPoint(x: 120, y: 40), control1: CGPoint(x: 92, y: 4), control2: CGPoint(x: 106, y: 24))
        upper.addCurve(to: CGPoint(x: 0, y: 40), control1: CGPoint(x: 80, y: 47), control2: CGPoint(x: 40, y: 47))
        upper.closeSubpath()
        let lower = CGMutablePath()
        lower.move(to: CGPoint(x: 2, y: 45))
        lower.addCurve(to: CGPoint(x: 118, y: 45), control1: CGPoint(x: 40, y: 53), control2: CGPoint(x: 80, y: 53))
        lower.addCurve(to: CGPoint(x: 2, y: 45), control1: CGPoint(x: 98, y: 92), control2: CGPoint(x: 22, y: 92))
        lower.closeSubpath()

        let scale = side * 0.6 / 120
        let lips = CAShapeLayer()
        let path = CGMutablePath()
        path.addPath(upper)
        path.addPath(lower)
        lips.path = path
        lips.fillColor = OverlayPalette.white
        lips.bounds = CGRect(x: 0, y: 0, width: 120, height: 84)
        lips.position = CGPoint(x: side / 2, y: side / 2 + side * 0.02)
        lips.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        lips.shadowColor = OverlayPalette.shade(1)
        lips.shadowOpacity = 0.25
        lips.shadowRadius = 6
        lips.shadowOffset = .zero
        icon.addSublayer(lips)

        // Soft top sheen, like a glossy home-screen icon.
        let sheen = CAGradientLayer()
        sheen.frame = icon.bounds
        sheen.colors = [CGColor(red: 1, green: 1, blue: 1, alpha: 0.22), CGColor(red: 1, green: 1, blue: 1, alpha: 0)]
        sheen.startPoint = CGPoint(x: 0.5, y: 0)
        sheen.endPoint = CGPoint(x: 0.5, y: 0.55)
        icon.addSublayer(sheen)

        // The rounded mask clips the shadow, so the glow sits on a wrapper.
        let wrapper = CALayer()
        wrapper.bounds = icon.bounds
        wrapper.shadowColor = OverlayPalette.pink
        wrapper.shadowOpacity = 0.6
        wrapper.shadowRadius = 26
        wrapper.shadowOffset = .zero
        wrapper.shadowPath = CGPath(roundedRect: icon.bounds, cornerWidth: icon.cornerRadius,
                                    cornerHeight: icon.cornerRadius, transform: nil)
        icon.position = CGPoint(x: side / 2, y: side / 2)
        wrapper.addSublayer(icon)
        return wrapper
    }
}
