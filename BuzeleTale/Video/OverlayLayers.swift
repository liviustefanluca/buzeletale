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
    /// PERFECT lyric shimmer and glow.
    static let gold = hex("#FFD447")
    /// Edge around a BUN lyric word.
    static let goodEdge = hex("#2E5A00")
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
        case .perfect: return pink
        case .good: return lime
        case .miss: return miss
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
        let sorted = frames.enumerated()
            .sorted { $0.element.0 == $1.element.0 ? $0.offset < $1.offset : $0.element.0 < $1.element.0 }
            .map(\.element)
        let start = sorted.first?.0 ?? 0
        let end = sorted.last?.0 ?? 0
        let duration = max(end - start, 0.001)
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = sorted.map(\.1)
        animation.keyTimes = sorted.map { NSNumber(value: min(1, max(0, ($0.0 - start) / duration))) }
        animation.calculationMode = mode
        animation.duration = duration
        if start >= 0 {
            animation.beginTime = AVCoreAnimationBeginTimeAtZero + start
        } else {
            // Starts before the video: begin at video zero, already `-start` seconds in.
            animation.beginTime = AVCoreAnimationBeginTimeAtZero
            animation.timeOffset = -start
        }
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

struct OverlayBuilder {
    static let canvas = CGSize(width: 1080, height: 1920)

    let song: Song
    let log: TakeLog
    let rank: Int?
    /// Song time of the first video frame.
    let firstSongTime: TimeInterval
    /// Total video duration (including any freeze-frame tail).
    let duration: TimeInterval
    /// Video time when the end card starts.
    let endCardStart: TimeInterval

    private var width: CGFloat { Self.canvas.width }
    private var height: CGFloat { Self.canvas.height }
    private let margin: CGFloat = 60

    private func vt(_ songTime: TimeInterval) -> TimeInterval { songTime - firstSongTime }

    private var handleText: String? {
        let trimmed = log.handle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.hasPrefix("@") ? trimmed : "@" + trimmed
    }

    /// Word results in verdict order.
    private var results: [WordResult] { log.words.sorted { $0.decidedAt < $1.decidedAt } }

    func build() -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: Self.canvas)
        root.isGeometryFlipped = true
        root.masksToBounds = true

        let live = CALayer()
        live.frame = root.bounds
        live.addSublayer(scrims())
        live.addSublayer(karaoke())
        live.addSublayer(hud())
        live.addSublayer(popups())
        live.add(OverlayAnim.keyframes("opacity", [(endCardStart, 1.0), (endCardStart + 0.3, 0.0)]), forKey: "endFade")
        root.addSublayer(live)

        root.addSublayer(endCard())
        Self.drawText(in: root)
        return root
    }

    /// The overlay tree is never attached to a window, so nothing triggers CATextLayer drawing.
    /// Draw every text layer (masks included) now, so the export renders real glyphs.
    private static func drawText(in layer: CALayer) {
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

    private func hud() -> CALayer {
        let group = CALayer()
        group.frame = CGRect(origin: .zero, size: Self.canvas)

        // Left column: wordmark, handle, tag.
        let wordmark = OverlayText.layer(OverlayText.attributed("BUZELETALE", font: OverlayFont.heavy(34),
                                                                color: OverlayPalette.pink, kern: 5))
        wordmark.frame.origin = CGPoint(x: margin, y: 96)
        group.addSublayer(wordmark)

        var y: CGFloat = wordmark.frame.maxY + 2
        if let handle = handleText {
            let label = OverlayText.fittedLabel(handle, size: 46, minSize: 28, color: OverlayPalette.white, maxWidth: 560)
            label.frame.origin = CGPoint(x: margin, y: y)
            group.addSublayer(label)
            y = label.frame.maxY + 10
        } else {
            y += 10
        }

        let tagText = OverlayText.layer(OverlayText.attributed("O SINGURĂ DUBLĂ", font: OverlayFont.heavy(24),
                                                               color: OverlayPalette.lime, kern: 2))
        let pill = CALayer()
        pill.frame = CGRect(x: margin, y: y, width: tagText.bounds.width + 36, height: tagText.bounds.height + 14)
        pill.cornerRadius = pill.bounds.height / 2
        pill.borderWidth = 3
        pill.borderColor = OverlayPalette.lime
        pill.backgroundColor = OverlayPalette.shade(0.35)
        tagText.frame.origin = CGPoint(x: 18, y: 7)
        pill.addSublayer(tagText)
        group.addSublayer(pill)

        // Right column: SCOR label, score, sync meter, combo.
        let right = width - margin
        let scoreLabel = OverlayText.layer(OverlayText.attributed("SCOR", font: OverlayFont.heavy(26),
                                                                  color: OverlayPalette.secondary, kern: 3))
        scoreLabel.frame.origin = CGPoint(x: right - scoreLabel.bounds.width, y: 96)
        group.addSublayer(scoreLabel)

        let scoreTop = scoreLabel.frame.maxY - 8
        var scoreBottom = scoreTop
        for layer in scoreLayers(rightEdge: right, top: scoreTop) {
            scoreBottom = max(scoreBottom, layer.frame.maxY)
            group.addSublayer(layer)
        }

        let meterTop = scoreBottom + 6
        group.addSublayer(syncMeter(frame: CGRect(x: right - 320, y: meterTop, width: 320, height: 16)))

        group.addSublayer(comboBadge(rightEdge: right, top: meterTop + 34))
        return group
    }

    /// One layer per score value, each visible from its verdict until the next change.
    private func scoreLayers(rightEdge: CGFloat, top: CGFloat) -> [CALayer] {
        var changes: [(TimeInterval, Int)] = [(-.greatestFiniteMagnitude, 0)]
        var running = 0
        for result in results where result.points != 0 {
            running += result.points
            changes.append((vt(result.decidedAt), running))
        }
        var layers: [CALayer] = []
        for (index, change) in changes.enumerated() {
            let next = index + 1 < changes.count ? changes[index + 1].0 : nil
            if let next, next <= 0 { continue } // replaced before the video starts
            let text = OverlayText.layer(OverlayText.attributed(OverlayText.score(change.1), font: OverlayFont.heavy(96),
                                                                color: OverlayPalette.white))
            text.anchorPoint = CGPoint(x: 1, y: 0.5)
            text.frame.origin = CGPoint(x: rightEdge - text.bounds.width, y: top)
            text.opacity = 0
            text.shadowColor = OverlayPalette.pink
            text.shadowOpacity = 0.6
            text.shadowRadius = 14
            text.shadowOffset = .zero
            let from = change.0 <= 0 ? 0 : change.0
            text.add(OverlayAnim.visible(from: from, to: next, fadeIn: 0.01, fadeOut: 0.01), forKey: "window")
            if change.0 > 0 { text.add(OverlayAnim.bump(at: change.0, from: 1.18), forKey: "bump") }
            layers.append(text)
        }
        return layers
    }

    private func syncMeter(frame: CGRect) -> CALayer {
        let track = CALayer()
        track.frame = frame
        track.cornerRadius = frame.height / 2
        track.backgroundColor = CGColor(red: 1, green: 1, blue: 1, alpha: 0.18)
        track.masksToBounds = true

        let fill = CAGradientLayer()
        fill.colors = [OverlayPalette.pink, OverlayPalette.lime]
        fill.startPoint = CGPoint(x: 0, y: 0.5)
        fill.endPoint = CGPoint(x: 1, y: 0.5)
        fill.anchorPoint = CGPoint(x: 0, y: 0.5)
        fill.frame = track.bounds
        fill.cornerRadius = frame.height / 2

        let ticks = log.ticks.sorted { $0.t < $1.t }
        if ticks.isEmpty {
            fill.transform = CATransform3DMakeScale(0.001, 1, 1)
        } else {
            let frames: [(TimeInterval, Any)] = ticks.map { (vt($0.t), max(0.001, min(1, $0.sync))) }
            fill.add(OverlayAnim.keyframes("transform.scale.x", frames), forKey: "sync")
        }
        track.addSublayer(fill)
        return track
    }

    private func comboBadge(rightEdge: CGFloat, top: CGFloat) -> CALayer {
        let size = CGSize(width: 170, height: 70)
        let pill = CALayer()
        pill.frame = CGRect(x: rightEdge - size.width, y: top, width: size.width, height: size.height)
        pill.cornerRadius = size.height / 2
        pill.backgroundColor = OverlayPalette.pink
        pill.opacity = 0

        // Combo segments: value after each verdict, visible while >= 2.
        var segments: [(start: TimeInterval, combo: Int)] = []
        for result in results {
            let t = vt(result.decidedAt)
            if segments.last?.combo != result.combo { segments.append((t, result.combo)) }
        }
        var pillFrames: [(TimeInterval, Any)] = [(0, 0.0)]
        for (index, segment) in segments.enumerated() {
            let end = index + 1 < segments.count ? segments[index + 1].start : nil
            let on = segment.combo >= 2
            pillFrames.append((max(0, segment.start), pillFrames.last?.1 ?? 0.0))
            pillFrames.append((max(0, segment.start) + 0.02, on ? 1.0 : 0.0))
            guard on, end.map({ $0 > 0 }) ?? true else { continue }
            let text = OverlayText.layer(OverlayText.attributed("x\(segment.combo)", font: OverlayFont.heavy(48),
                                                                color: OverlayPalette.white, alignment: .center),
                                         maxWidth: size.width, wrapped: true)
            text.frame = CGRect(x: 0, y: (size.height - text.bounds.height) / 2, width: size.width,
                                height: text.bounds.height)
            text.opacity = 0
            text.add(OverlayAnim.visible(from: segment.start, to: end, fadeIn: 0.01, fadeOut: 0.01), forKey: "window")
            if segment.start > 0 { text.add(OverlayAnim.bump(at: segment.start, from: 1.45), forKey: "bump") }
            pill.addSublayer(text)
        }
        pill.add(OverlayAnim.keyframes("opacity", pillFrames), forKey: "visible")
        if let first = segments.first(where: { $0.combo >= 2 }), first.start > 0 {
            pill.add(OverlayAnim.bump(at: first.start, from: 1.3, duration: 0.25), forKey: "bump")
        }
        return pill
    }

    // MARK: Karaoke (bottom)

    private func karaoke() -> CALayer {
        let group = CALayer()
        group.frame = CGRect(origin: .zero, size: Self.canvas)

        let lines = song.takeLines.sorted { $0.start < $1.start }
        guard !lines.isEmpty else { return group }
        let resultByWord = Dictionary(log.words.map { ($0.wordId, $0) }, uniquingKeysWith: { _, last in last })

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
        let blockBottom: CGFloat = 1490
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
                    container.addSublayer(wordLayer(item.word, text: item.text, frame: CGRect(origin: CGPoint(x: x, y: y), size: item.size),
                                                    result: resultByWord[item.word.id]))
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

    /// One lyric word, matching the live view:
    /// - while it is sung only the letter OUTLINES sweep in (cyan); the fill stays white,
    /// - the verdict colors the fill at once with a pop: PERFECT a moving gold shimmer, glow and sparkles,
    ///   BUN lime, RATAT dimmed orange.
    /// Colors sit on plain layers masked by text so they can be keyframed reliably.
    private func wordLayer(_ word: LyricWord, text: NSAttributedString, frame: CGRect, result: WordResult?) -> CALayer {
        let root = CALayer()
        root.frame = frame
        let bounds = root.bounds
        let start = vt(word.start)
        let end = max(vt(word.end), start + 0.05)
        let decided = result.map { max(vt($0.decidedAt), start + 0.06) }
        let judgement = result?.judgement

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
        sweepMask.add(OverlayAnim.keyframes("transform.scale.x", [(start, 0.0001), (end, 1.0)]), forKey: "sweep")
        sweep.mask = sweepMask

        let outline = CALayer()
        outline.frame = CGRect(origin: .zero, size: padded.size)
        outline.backgroundColor = OverlayPalette.cyan
        outline.mask = textMask(stroke, frame: CGRect(x: pad, y: pad, width: bounds.width, height: bounds.height))
        if let decided, let judgement {
            let edge: CGColor
            switch judgement {
            case .perfect: edge = OverlayPalette.pink
            case .good: edge = OverlayPalette.goodEdge
            case .miss: edge = OverlayPalette.shade(0.35)
            }
            outline.add(OverlayAnim.keyframes("backgroundColor",
                                              [(decided - 0.001, OverlayPalette.cyan), (decided, edge)]),
                        forKey: "edge")
        }
        sweep.addSublayer(outline)
        root.addSublayer(sweep)

        // Fill: white until the verdict, then the verdict color.
        let fill = CALayer()
        fill.frame = bounds
        fill.backgroundColor = OverlayPalette.lyricWhite
        fill.mask = textMask(text, frame: bounds)
        if let decided, let judgement {
            let color: CGColor
            switch judgement {
            case .perfect: color = OverlayPalette.gold
            case .good: color = OverlayPalette.lime
            case .miss: color = OverlayPalette.hex("#FF5A36", alpha: 0.8)
            }
            fill.add(OverlayAnim.keyframes("backgroundColor",
                                           [(decided - 0.001, OverlayPalette.lyricWhite), (decided, color)]),
                     forKey: "color")
        }
        root.addSublayer(fill)

        // Glow: cyan while sung, then gold or lime.
        root.shadowOffset = .zero
        root.shadowRadius = 16
        root.shadowColor = OverlayPalette.cyan
        var glow: [(TimeInterval, Any)] = [(start, 0.0), (start + 0.08, 0.5)]
        if let decided, let judgement {
            let (color, strength): (CGColor, Double)
            switch judgement {
            case .perfect: (color, strength) = (OverlayPalette.gold, 0.95)
            case .good: (color, strength) = (OverlayPalette.lime, 0.7)
            case .miss: (color, strength) = (OverlayPalette.clear, 0)
            }
            glow.append((decided - 0.001, 0.5))
            glow.append((decided, strength))
            root.add(OverlayAnim.keyframes("shadowColor", [(decided - 0.001, OverlayPalette.cyan), (decided, color)]),
                     forKey: "glowColor")
        }
        root.add(OverlayAnim.keyframes("shadowOpacity", glow), forKey: "glow")

        guard let decided, let judgement else { return root }

        // Pop on the verdict.
        root.add(OverlayAnim.keyframes("transform.scale", [(decided, 1.0), (decided + 0.11, 1.28), (decided + 0.32, 1.0)]),
                 forKey: "pop")

        if judgement == .perfect {
            root.addSublayer(shimmer(text: text, bounds: bounds, from: decided))
            for star in sparkles(seed: word.id, bounds: bounds, at: decided) { root.addSublayer(star) }
        }
        return root
    }

    private func textMask(_ text: NSAttributedString, frame: CGRect) -> CATextLayer {
        let mask = CATextLayer()
        mask.string = text
        mask.contentsScale = 2
        mask.frame = frame
        return mask
    }

    /// Gold, white and pink bands sliding through a PERFECT word, looping from the verdict on.
    private func shimmer(text: NSAttributedString, bounds: CGRect, from decided: TimeInterval) -> CALayer {
        let holder = CALayer()
        holder.frame = bounds
        holder.mask = textMask(text, frame: bounds)
        holder.opacity = 0
        holder.add(OverlayAnim.keyframes("opacity", [(decided, 0.0), (decided + 0.06, 1.0)]), forKey: "show")

        // Two copies of the pattern side by side; sliding one pattern width loops seamlessly.
        let w = max(bounds.width, 1)
        let band = CAGradientLayer()
        let g = OverlayPalette.gold, white = OverlayPalette.white, pink = OverlayPalette.pink
        band.colors = [g, white, g, pink, g, white, g, pink, g]
        band.startPoint = CGPoint(x: 0, y: 0.35)
        band.endPoint = CGPoint(x: 1, y: 0.65)
        band.anchorPoint = .zero
        band.bounds = CGRect(x: 0, y: 0, width: 2 * w, height: bounds.height)
        band.position = CGPoint(x: -w, y: 0)
        let slide = CABasicAnimation(keyPath: "position.x")
        slide.fromValue = -w
        slide.toValue = 0
        slide.duration = 1.1
        slide.repeatCount = .greatestFiniteMagnitude
        slide.beginTime = AVCoreAnimationBeginTimeAtZero + max(decided, 0.001)
        slide.isRemovedOnCompletion = false
        band.add(slide, forKey: "slide")
        holder.addSublayer(band)
        return holder
    }

    /// Sparkle burst around a PERFECT word, then three stars that keep twinkling while the line shows.
    private func sparkles(seed: Int, bounds: CGRect, at decided: TimeInterval) -> [CALayer] {
        var rng = SeededRandom(seed: UInt64(truncatingIfNeeded: seed &* 7919 &+ 17))
        let colors = [OverlayPalette.white, OverlayPalette.gold, OverlayPalette.pink]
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

    private func popups() -> CALayer {
        let group = CALayer()
        group.frame = CGRect(origin: .zero, size: Self.canvas)
        let life: TimeInterval = 0.8

        for (index, result) in results.enumerated() {
            let t = vt(result.decidedAt)
            if t + life <= 0 || t >= endCardStart { continue }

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
            let y: CGFloat = 1060 + CGFloat(r2) * 40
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
            group.addSublayer(layer)
        }
        return group
    }

    // MARK: End card

    private func endCard() -> CALayer {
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

        let ctaText = OverlayText.layer(OverlayText.attributed("Poți mai bine? BuzeleTale", font: OverlayFont.heavy(46),
                                                               color: OverlayPalette.white))
        let cta = CALayer()
        cta.bounds = CGRect(x: 0, y: 0, width: ctaText.bounds.width + 90, height: ctaText.bounds.height + 44)
        cta.cornerRadius = cta.bounds.height / 2
        cta.backgroundColor = OverlayPalette.pink
        cta.shadowColor = OverlayPalette.pink
        cta.shadowOpacity = 0.7
        cta.shadowRadius = 24
        cta.shadowOffset = .zero
        ctaText.frame.origin = CGPoint(x: 45, y: 22)
        cta.addSublayer(ctaText)
        center(cta, top: max(bottom + 90, 1240))
        cta.add(OverlayAnim.bump(at: endCardStart + 0.6, from: 0.8, duration: 0.3), forKey: "bump")
        return group
    }
}
