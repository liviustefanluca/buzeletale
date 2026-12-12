import AVFoundation
import Foundation
import QuartzCore

/// Composes the shareable 1080x1920 MP4: raw camera video + song audio for the same span +
/// the animated overlay from OverlayLayers.swift, burned in with AVVideoCompositionCoreAnimationTool.
struct OverlayExporter: TakeExporting {
    static let renderSize = CGSize(width: 1080, height: 1920)
    static let frameRate: Int32 = 30
    /// Length of the final score card at the end of the video.
    static let endCardLength: TimeInterval = 2.5

    func export(rawVideo: URL,
                rawVideoFirstSongTime: TimeInterval,
                song: Song,
                log: TakeLog,
                rank: Int?,
                outputURL: URL,
                progress: @escaping (Double) -> Void) async throws -> URL {
        let firstSongTime = rawVideoFirstSongTime

        // Source video.
        let rawAsset = AVURLAsset(url: rawVideo)
        guard let sourceVideo = try await rawAsset.loadTracks(withMediaType: .video).first else {
            throw OverlayExportError.noVideoTrack
        }
        let (sourceRange, naturalSize, preferredTransform) =
            try await sourceVideo.load(.timeRange, .naturalSize, .preferredTransform)
        let videoDuration = sourceRange.duration
        guard videoDuration.seconds > 0.1 else { throw OverlayExportError.videoTooShort }

        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video,
                                                           preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw OverlayExportError.compositionFailed("video track")
        }
        try videoTrack.insertTimeRange(sourceRange, of: sourceVideo, at: .zero)

        // The end card needs ~2.5 s after the take ends. If the recording stops too soon after takeEnd,
        // hold the last frame (freeze) for the missing time.
        var total = videoDuration
        let tail = videoDuration.seconds - (song.takeEnd - firstSongTime)
        let freeze = Self.endCardLength - min(max(tail, 0), Self.endCardLength)
        if freeze > 0.05 {
            let oneFrame = CMTime(value: 1, timescale: Self.frameRate)
            let lastFrame = CMTimeRange(start: CMTimeSubtract(sourceRange.end, oneFrame), duration: oneFrame)
            do {
                try videoTrack.insertTimeRange(lastFrame, of: sourceVideo, at: videoDuration)
                let freezeTime = CMTime(seconds: freeze, preferredTimescale: 600)
                videoTrack.scaleTimeRange(CMTimeRange(start: videoDuration, duration: oneFrame), toDuration: freezeTime)
                total = CMTimeAdd(videoDuration, freezeTime)
            } catch {
                total = videoDuration // no freeze; the card overlaps the end of the take instead
            }
        }
        let totalTime = total
        let totalSeconds = total.seconds
        let endCardStart = max(0, totalSeconds - Self.endCardLength)

        // Song audio for the same span (song time firstSongTime ..< firstSongTime + total).
        let audioMix = await Self.addSongAudio(to: composition, song: song, firstSongTime: firstSongTime,
                                               totalSeconds: totalSeconds)

        // Video composition with the overlay. Layers are built on the main thread.
        let fill = Self.aspectFillTransform(naturalSize: naturalSize, preferredTransform: preferredTransform)
        let videoComposition: AVMutableVideoComposition = await MainActor.run {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }

            let parent = CALayer()
            parent.frame = CGRect(origin: .zero, size: Self.renderSize)
            let videoLayer = CALayer()
            videoLayer.frame = parent.bounds
            parent.addSublayer(videoLayer)
            let overlay = OverlayBuilder(song: song, log: log, rank: rank, firstSongTime: firstSongTime,
                                         duration: totalSeconds, endCardStart: endCardStart).build()
            overlay.frame = parent.bounds
            parent.addSublayer(overlay)

            let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
            layerInstruction.setTransform(fill, at: .zero)
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: .zero, duration: totalTime)
            instruction.backgroundColor = OverlayPalette.black
            instruction.layerInstructions = [layerInstruction]

            let composition = AVMutableVideoComposition()
            composition.renderSize = Self.renderSize
            composition.frameDuration = CMTime(value: 1, timescale: Self.frameRate)
            composition.instructions = [instruction]
            composition.animationTool = AVVideoCompositionCoreAnimationTool(
                postProcessingAsVideoLayer: videoLayer, in: parent)
            return composition
        }

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw OverlayExportError.exportFailed("Could not create the export session.")
        }
        session.videoComposition = videoComposition
        session.audioMix = audioMix
        session.shouldOptimizeForNetworkUse = true

        try? FileManager.default.removeItem(at: outputURL)

        let reporter = Task {
            for await state in session.states(updateInterval: 0.1) {
                if case .exporting(let exportProgress) = state {
                    let fraction = exportProgress.fractionCompleted
                    DispatchQueue.main.async { progress(min(1, max(0, fraction))) }
                }
            }
        }
        defer { reporter.cancel() }
        do {
            try await session.export(to: outputURL, as: .mp4)
        } catch {
            throw OverlayExportError.exportFailed(error.localizedDescription)
        }
        DispatchQueue.main.async { progress(1) }
        return outputURL
    }

    /// Adds the song audio for song time firstSongTime ..< firstSongTime + totalSeconds to `composition`,
    /// with a short fade in and a fade out over the last second. Nil (silent video) if the song can't be read.
    static func addSongAudio(to composition: AVMutableComposition, song: Song, firstSongTime: TimeInterval,
                             totalSeconds: TimeInterval) async -> AVAudioMix? {
        do {
            let songAsset = AVURLAsset(url: song.audioURL)
            async let audioTracks = songAsset.loadTracks(withMediaType: .audio)
            async let audioLength = songAsset.load(.duration)
            guard let sourceAudio = try await audioTracks.first else { return nil }
            let audioSeconds = try await audioLength.seconds
            let songStart = max(0, firstSongTime)
            let insertAt = max(0, -firstSongTime)
            let length = min(totalSeconds - insertAt, audioSeconds - songStart)
            guard length > 0.05,
                  let audioTrack = composition.addMutableTrack(withMediaType: .audio,
                                                               preferredTrackID: kCMPersistentTrackID_Invalid) else {
                return nil
            }
            let range = CMTimeRange(start: CMTime(seconds: songStart, preferredTimescale: 48_000),
                                    duration: CMTime(seconds: length, preferredTimescale: 48_000))
            try audioTrack.insertTimeRange(range, of: sourceAudio,
                                           at: CMTime(seconds: insertAt, preferredTimescale: 48_000))
            // Short fade in, and fade out over the last second (the end card).
            let parameters = AVMutableAudioMixInputParameters(track: audioTrack)
            let audioEnd = insertAt + length
            parameters.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1, timeRange: CMTimeRange(
                start: CMTime(seconds: insertAt, preferredTimescale: 600),
                duration: CMTime(seconds: min(0.15, length / 4), preferredTimescale: 600)))
            let fadeOut = min(1.0, length / 4)
            parameters.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(
                start: CMTime(seconds: audioEnd - fadeOut, preferredTimescale: 600),
                duration: CMTime(seconds: fadeOut, preferredTimescale: 600)))
            let mix = AVMutableAudioMix()
            mix.inputParameters = [parameters]
            return mix
        } catch {
            // Without the song the video is still worth sharing; export it silent.
            return nil
        }
    }

    // MARK: Live path: add the audio to a video that already has the overlay

    func addAudio(toComposedVideo video: URL,
                  firstSongTime: TimeInterval,
                  song: Song,
                  outputURL: URL,
                  progress: @escaping (Double) -> Void) async throws -> URL {
        let asset = AVURLAsset(url: video)
        guard let sourceVideo = try await asset.loadTracks(withMediaType: .video).first else {
            throw OverlayExportError.noVideoTrack
        }
        let (sourceRange, formats, transform) =
            try await sourceVideo.load(.timeRange, .formatDescriptions, .preferredTransform)
        guard sourceRange.duration.seconds > 0.1 else { throw OverlayExportError.videoTooShort }

        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video,
                                                           preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw OverlayExportError.compositionFailed("video track")
        }
        try videoTrack.insertTimeRange(sourceRange, of: sourceVideo, at: .zero)
        let totalSeconds = sourceRange.duration.seconds
        let audioMix = await Self.addSongAudio(to: composition, song: song, firstSongTime: firstSongTime,
                                               totalSeconds: totalSeconds)
        let audioTracks = composition.tracks(withMediaType: .audio)

        // Video: copied sample by sample (no decode). Audio: mixed (fades) to PCM, encoded to AAC.
        let reader = try AVAssetReader(asset: composition)
        let videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: nil)
        videoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOutput) else { throw OverlayExportError.exportFailed("Cannot read the video.") }
        reader.add(videoOutput)
        var audioOutput: AVAssetReaderAudioMixOutput?
        if !audioTracks.isEmpty {
            let output = AVAssetReaderAudioMixOutput(audioTracks: audioTracks, audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
            output.audioMix = audioMix
            if reader.canAdd(output) {
                reader.add(output)
                audioOutput = output
            }
        }

        try? FileManager.default.removeItem(at: outputURL)
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil,
                                            sourceFormatHint: formats.first)
        videoInput.transform = transform
        videoInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoInput) else { throw OverlayExportError.exportFailed("Cannot write the video.") }
        writer.add(videoInput)
        var audioInput: AVAssetWriterInput?
        if audioOutput != nil {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 192_000,
            ])
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) {
                writer.add(input)
                audioInput = input
            }
        }

        guard reader.startReading() else {
            throw OverlayExportError.exportFailed(reader.error?.localizedDescription ?? "Cannot start reading.")
        }
        guard writer.startWriting() else {
            throw OverlayExportError.exportFailed(writer.error?.localizedDescription ?? "Cannot start writing.")
        }
        writer.startSession(atSourceTime: .zero)

        var pumps: [(AVAssetWriterInput, AVAssetReaderOutput, Bool)] = [(videoInput, videoOutput, true)]
        if let audioInput, let audioOutput { pumps.append((audioInput, audioOutput, false)) }
        await withTaskGroup(of: Void.self) { group in
            for (index, (input, output, reportsProgress)) in pumps.enumerated() {
                group.addTask {
                    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                        let queue = DispatchQueue(label: "buzeletale.mux.\(index)")
                        input.requestMediaDataWhenReady(on: queue) {
                            while input.isReadyForMoreMediaData {
                                guard let sample = output.copyNextSampleBuffer() else {
                                    input.markAsFinished()
                                    done.resume()
                                    return
                                }
                                if reportsProgress {
                                    let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                                    if t.isFinite, totalSeconds > 0 {
                                        let fraction = min(1, max(0, t / totalSeconds))
                                        DispatchQueue.main.async { progress(fraction * 0.98) }
                                    }
                                }
                                if !input.append(sample) {
                                    input.markAsFinished()
                                    done.resume()
                                    return
                                }
                            }
                        }
                    }
                }
            }
        }

        if reader.status == .failed {
            writer.cancelWriting()
            throw OverlayExportError.exportFailed(reader.error?.localizedDescription ?? "Reading failed.")
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw OverlayExportError.exportFailed(writer.error?.localizedDescription ?? "Writing failed.")
        }
        DispatchQueue.main.async { progress(1) }
        return outputURL
    }

    /// Transform that aspect-fills (center crop) the source track into renderSize.
    static func aspectFillTransform(naturalSize: CGSize, preferredTransform: CGAffineTransform) -> CGAffineTransform {
        let rect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let width = abs(rect.width), height = abs(rect.height)
        guard width > 0, height > 0 else { return preferredTransform }
        let scale = max(renderSize.width / width, renderSize.height / height)
        return preferredTransform
            .concatenating(CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: (renderSize.width - width * scale) / 2,
                                             y: (renderSize.height - height * scale) / 2))
    }
}

enum OverlayExportError: LocalizedError {
    case noVideoTrack
    case videoTooShort
    case compositionFailed(String)
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: return "Export: the recorded take has no video track."
        case .videoTooShort: return "Export: the recorded take is too short."
        case .compositionFailed(let what): return "Export: could not build the composition (\(what))."
        case .exportFailed(let message): return "Export failed: \(message)"
        }
    }
}
