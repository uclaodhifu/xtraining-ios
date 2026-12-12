import SwiftUI
import UIKit

#if INTERNAL
import QuartzCore

/// 内部版帧率与掉帧监测器（仅 INTERNAL 构建编译生效，送审版不包含此类）
@MainActor
final class HitchMonitor {
    static let shared = HitchMonitor()

    /// 当前页面名（各页面 onAppear 时设置）
    static var currentPage: String = "首页" {
        didSet {
            guard oldValue != currentPage else { return }
            shared.flushIfNeeded()
        }
    }

    struct Bucket: Equatable {
        var count: Int = 0
        var maxMs: Int = 0
    }

    struct SummaryKey: Hashable {
        let page: String
        let scene: String // "返回" 或 "浏览"
    }

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var lastTargetTimestamp: CFTimeInterval = 0
    private var lastFlushTime: CFTimeInterval = 0
    private var buckets: [SummaryKey: Bucket] = [:]
    private var navControllers = NSHashTable<UINavigationController>.weakObjects()
    private var lastNavScanTime: CFTimeInterval = 0

    /// 默认写入 BugLog；单元测试可覆写以拦截汇总行
    var logSink: (String) -> Void = { BugLog.add($0) }
    /// 默认检查活跃 UINavigationController.transitionCoordinator；单元测试可覆写
    var isPoppingOverride: (() -> Bool)? = nil

    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWillResignActive),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    func start() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(onDisplayLink(_:)))
        let maxFPS = max(60, UIScreen.main.maximumFramesPerSecond)
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: 60,
            maximum: Float(maxFPS),
            preferred: Float(maxFPS)
        )
        link.add(to: .main, forMode: .common)
        displayLink = link
        lastTimestamp = 0
        lastTargetTimestamp = 0
        lastFlushTime = CACurrentMediaTime()
    }

    func stop() {
        flushIfNeeded()
        displayLink?.invalidate()
        displayLink = nil
        lastTimestamp = 0
        lastTargetTimestamp = 0
    }

    func registerNavigationController(_ nav: UINavigationController) {
        if !navControllers.contains(nav) {
            navControllers.add(nav)
        }
    }

    @objc private func handleWillResignActive() {
        flushIfNeeded()
        displayLink?.isPaused = true
        lastTimestamp = 0
        lastTargetTimestamp = 0
    }

    @objc private func handleDidBecomeActive() {
        lastTimestamp = 0
        lastTargetTimestamp = 0
        lastFlushTime = CACurrentMediaTime()
        displayLink?.isPaused = false
    }

    @objc private func onDisplayLink(_ link: CADisplayLink) {
        let maxFPS = max(60, UIScreen.main.maximumFramesPerSecond)
        let expected = 1.0 / Double(maxFPS)
        recordFrame(
            timestamp: link.timestamp,
            targetTimestamp: link.targetTimestamp,
            expectedFrameDuration: expected,
            mediaNow: CACurrentMediaTime()
        )
    }

    /// 记录单帧耗时；dt 超过 1.5 × 预期帧时长且确实错过了计划 VSync 时记为掉帧
    func recordFrame(
        timestamp: CFTimeInterval,
        targetTimestamp: CFTimeInterval,
        expectedFrameDuration: CFTimeInterval,
        mediaNow: CFTimeInterval? = nil
    ) {
        defer {
            lastTimestamp = timestamp
            lastTargetTimestamp = targetTimestamp
        }

        let clock = mediaNow ?? timestamp
        if lastFlushTime == 0 {
            lastFlushTime = clock
        }

        if lastTimestamp > 0 {
            let dt = timestamp - lastTimestamp
            if dt > 0, dt < 1.0 {
                let threshold = expectedFrameDuration * 1.5
                if dt > threshold {
                    let missedPlannedVSync: Bool
                    if lastTargetTimestamp > 0 {
                        missedPlannedVSync = (timestamp - lastTargetTimestamp) > expectedFrameDuration * 0.5
                    } else {
                        missedPlannedVSync = true
                    }

                    if missedPlannedVSync {
                        let scene = isPoppingNow(mediaNow: clock) ? "返回" : "浏览"
                        let key = SummaryKey(page: Self.currentPage, scene: scene)
                        let ms = Int((dt * 1000.0).rounded())
                        var b = buckets[key] ?? Bucket()
                        b.count += 1
                        if ms > b.maxMs { b.maxMs = ms }
                        buckets[key] = b
                    }
                }
            }
        }

        if clock - lastFlushTime >= 5.0 {
            flushIfNeeded(now: clock)
        }
    }

    func flushIfNeeded(now: CFTimeInterval = CACurrentMediaTime()) {
        lastFlushTime = now
        guard !buckets.isEmpty else { return }
        let snapshot = buckets
        buckets.removeAll(keepingCapacity: true)
        let sortedKeys = snapshot.keys.sorted {
            if $0.page != $1.page { return $0.page < $1.page }
            return $0.scene < $1.scene
        }
        for key in sortedKeys {
            guard let b = snapshot[key], b.count > 0 else { continue }
            logSink("卡顿 页面=\(key.page) 场景=\(key.scene) 掉帧=\(b.count) 最长=\(b.maxMs)ms")
        }
    }

    func resetForTesting() {
        buckets.removeAll()
        lastTimestamp = 0
        lastTargetTimestamp = 0
        lastFlushTime = 0
        isPoppingOverride = nil
        logSink = { BugLog.add($0) }
    }

    private func isPoppingNow(mediaNow: CFTimeInterval) -> Bool {
        if let override = isPoppingOverride {
            return override()
        }
        if navControllers.count == 0 || mediaNow - lastNavScanTime >= 2.0 {
            scanNavigationControllers()
            lastNavScanTime = mediaNow
        }
        for nav in navControllers.allObjects {
            if nav.transitionCoordinator != nil {
                return true
            }
        }
        return false
    }

    private func scanNavigationControllers() {
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for w in ws.windows where w.windowLevel == .normal {
                if let root = w.rootViewController {
                    collectNavs(from: root)
                }
            }
        }
    }

    private func collectNavs(from vc: UIViewController) {
        if let nav = vc as? UINavigationController {
            registerNavigationController(nav)
        }
        for child in vc.children {
            collectNavs(from: child)
        }
        if let presented = vc.presentedViewController, !presented.isBeingDismissed {
            collectNavs(from: presented)
        }
    }
}
#endif

extension View {
    /// 在内部版记录页面名供 HitchMonitor 归因；送审版为零开销空操作
    @ViewBuilder
    func trackPerfPage(_ name: String) -> some View {
        #if INTERNAL
        self.onAppear {
            HitchMonitor.currentPage = name
        }
        #else
        self
        #endif
    }
}
