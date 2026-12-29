import AVFoundation
import CoreGraphics
import ImageIO
import Vision

/// 逐帧追踪杠铃片：全程在手机上算，不上传
enum BarPathTracker {
    struct Output {
        var samples: [BarSample]
        var clip: BarTrackStore.Clip
    }

    /// - center：片子中心（画面左上角为原点，0–1）
    /// - diameter：片子直径占画面宽度的比例
    static func track(
        url: URL, from startAt: Double, center: CGPoint, diameter: Double, plateMM: Int,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> Output {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw BarTrackError.unreadable }
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let total = try await asset.load(.duration).seconds
        let size = VideoOrientation.uprightSize(natural: natural, transform: transform)
        let orientation = VideoOrientation.orientation(from: transform)
        guard total - startAt > 0.8, size.width > 0, size.height > 0, diameter > 0 else { throw BarTrackError.unreadable }
        let length = min(total - startAt, 120)

        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: startAt, preferredTimescale: 600),
            duration: CMTime(seconds: length, preferredTimescale: 600)
        )
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw BarTrackError.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw BarTrackError.unreadable }

        let aspect = Double(size.width / size.height)
        let meters = Double(plateMM) / 1000
        // 片子直径在横向占 diameter，纵向占 diameter × 宽高比
        let perMeterX = diameter / meters
        let perMeterY = diameter * aspect / meters
        let first = CGPoint(x: center.x, y: 1 - center.y)     // Vision 的原点在左下
        let box = CGRect(
            x: first.x - diameter / 2, y: first.y - diameter * aspect / 2,
            width: diameter, height: diameter * aspect
        ).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard box.width > 0.01, box.height > 0.01 else { throw BarTrackError.unreadable }
        let offset = CGVector(dx: first.x - box.midX, dy: first.y - box.midY)

        let sequence = VNSequenceRequestHandler()
        var last = VNDetectedObjectObservation(boundingBox: box)
        var samples: [BarSample] = []
        var seen = 0, misses = 0, longestGap = 0.0, lastGood = 0.0
        // 60 帧的视频隔一帧算一次：平均速度够用，时间省一半
        var next = 0.0

        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let t = CMSampleBufferGetPresentationTimeStamp(buffer).seconds - startAt
            guard t >= next, let pixels = CMSampleBufferGetImageBuffer(buffer) else { continue }
            next = t + 1 / 30 * 0.95
            seen += 1
            let request = VNTrackObjectRequest(detectedObjectObservation: last)
            request.trackingLevel = .accurate
            try? sequence.perform([request], on: pixels, orientation: orientation)
            if let o = request.results?.first as? VNDetectedObjectObservation, o.confidence >= 0.35 {
                last = o
                longestGap = max(longestGap, t - lastGood)
                lastGood = t
                let cx = Double(o.boundingBox.midX + offset.dx - first.x)
                let cy = Double(o.boundingBox.midY + offset.dy - first.y)
                samples.append(BarSample(t: t, x: cx / perMeterX, y: cy / perMeterY))
            } else {
                misses += 1
            }
            progress(min(1, t / length))
        }
        if reader.status == .failed { throw BarTrackError.unreadable }
        // 丢得多或中间断得久，宁可不给结论
        guard seen > 15, Double(misses) / Double(seen) <= 0.1, longestGap <= 0.35 else { throw BarTrackError.lost }
        progress(1)
        let clip = BarTrackStore.Clip(
            samples: samples, perMeterX: perMeterX, perMeterY: perMeterY,
            originX: center.x, originY: center.y, startAt: startAt, aspect: aspect
        )
        return Output(samples: samples, clip: clip)
    }
}
