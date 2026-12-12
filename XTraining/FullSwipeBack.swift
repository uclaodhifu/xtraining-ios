import SwiftUI
import UIKit
import ObjectiveC

// MARK: - 屏幕任意位置右滑返回（全屏跟手 pop；兼容 iOS 17+，与横向 TabView(.page) 无冲突）

private var kFullSwipeCoordinatorKey: UInt8 = 0

@MainActor
private final class FullSwipeBackCoordinator: NSObject, UIGestureRecognizerDelegate {
    weak var nav: UINavigationController?
    var pan: UIPanGestureRecognizer?
    var isEnabled: Bool = true

    func attach(to navigationController: UINavigationController) {
        if nav === navigationController, pan != nil {
            return
        }
        nav = navigationController
        guard let popGesture = navigationController.interactivePopGestureRecognizer,
              let gestureView = popGesture.view else {
            return
        }
        popGesture.isEnabled = true

        // 取出系统 interactivePopGestureRecognizer 的内部 transition target，获得原汁原味的跟手返回动画
        let handleSel = NSSelectorFromString("handleNavigationTransition:")
        var targetObj: AnyObject? = nil
        if let targets = popGesture.value(forKey: "_targets") as? [NSObject],
           let first = targets.first,
           let target = first.value(forKey: "target") as AnyObject?,
           target.responds(to: handleSel) {
            targetObj = target
        }

        let recognizer: UIPanGestureRecognizer
        if let targetObj {
            recognizer = UIPanGestureRecognizer(target: targetObj, action: handleSel)
        } else {
            recognizer = UIPanGestureRecognizer(target: self, action: #selector(handleFallbackPan(_:)))
        }
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = self
        gestureView.addGestureRecognizer(recognizer)
        pan = recognizer
    }

    @objc private func handleFallbackPan(_ gr: UIPanGestureRecognizer) {
        guard gr.state == .ended,
              let nav,
              nav.viewControllers.count > 1,
              gr.translation(in: gr.view).x > 80 || gr.velocity(in: gr.view).x > 400 else {
            return
        }
        nav.popViewController(animated: true)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard isEnabled,
              let nav,
              nav.viewControllers.count > 1,
              let pan = gestureRecognizer as? UIPanGestureRecognizer,
              let view = pan.view else {
            return false
        }
        if nav.transitionCoordinator != nil {
            return false
        }
        let velocity = pan.velocity(in: view)
        // 仅当明显向右滑动（水平速度 > 垂直速度）时触发
        guard velocity.x > 0, abs(velocity.x) > abs(velocity.y) * 1.1 else {
            return false
        }
        // 若触摸点下方有非分页的横向 ScrollView 且已向右滚出，先让它滚回最左；
        // 分页容器（TabView(.page) / _UIQueuingScrollView）静息时 contentOffset.x 常等于 bounds.width，交由调用方 enabled 参数控制
        let loc = pan.location(in: view)
        if let hit = view.hitTest(loc, with: nil), hasActiveNonPagingHorizontalScroll(from: hit) {
            return false
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        // 当处于可返回状态（例如分页第一页），让导航栈内 ScrollView / TabView(.page) / 列表手势等待右滑返回判定；
        // 垂直滚动或向左滑时 gestureRecognizerShouldBegin 会立刻返回 false，不影响原有滑动
        guard isEnabled,
              let nav,
              nav.viewControllers.count > 1,
              otherGestureRecognizer !== nav.interactivePopGestureRecognizer,
              otherGestureRecognizer is UIPanGestureRecognizer,
              let otherView = otherGestureRecognizer.view,
              otherView.isDescendant(of: nav.view) else {
            return false
        }
        guard let scroll = otherView as? UIScrollView else {
            return false
        }
        if !isPagingScrollView(scroll),
           scroll.contentSize.width > scroll.bounds.width + 1,
           scroll.contentOffset.x > 2 {
            return false
        }
        return true
    }

    private func isPagingScrollView(_ sv: UIScrollView) -> Bool {
        if sv.isPagingEnabled { return true }
        let cls = NSStringFromClass(type(of: sv))
        return cls.contains("Queuing") || cls.contains("Page")
    }

    private func hasActiveNonPagingHorizontalScroll(from leaf: UIView) -> Bool {
        var cur: UIView? = leaf
        while let v = cur {
            if let sv = v as? UIScrollView,
               sv.isScrollEnabled,
               !isPagingScrollView(sv),
               sv.contentSize.width > sv.bounds.width + 1,
               sv.contentOffset.x > 2 {
                return true
            }
            cur = v.superview
        }
        return false
    }
}

private struct FullSwipeBackInstaller: UIViewControllerRepresentable {
    let enabled: Bool

    func makeUIViewController(context: Context) -> ProbeViewController {
        ProbeViewController(enabled: enabled)
    }

    func updateUIViewController(_ uiViewController: ProbeViewController, context: Context) {
        uiViewController.enabled = enabled
        uiViewController.syncCoordinator()
    }

    final class ProbeViewController: UIViewController {
        var enabled: Bool

        init(enabled: Bool) {
            self.enabled = enabled
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            syncCoordinator()
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            syncCoordinator()
        }

        func syncCoordinator() {
            guard let nav = findNavigationController() else { return }
            let coord: FullSwipeBackCoordinator
            if let existing = objc_getAssociatedObject(nav, &kFullSwipeCoordinatorKey) as? FullSwipeBackCoordinator {
                coord = existing
            } else {
                coord = FullSwipeBackCoordinator()
                objc_setAssociatedObject(nav, &kFullSwipeCoordinatorKey, coord, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            }
            coord.attach(to: nav)
            coord.isEnabled = enabled
            #if INTERNAL
            HitchMonitor.shared.registerNavigationController(nav)
            #endif
        }

        private func findNavigationController() -> UINavigationController? {
            if let nav = navigationController { return nav }
            var p = parent
            while let cur = p {
                if let nav = cur as? UINavigationController { return nav }
                if let nav = cur.navigationController { return nav }
                p = cur.parent
            }
            return nil
        }
    }
}

extension View {
    /// 屏幕任意位置右滑跟手返回；带横向分栏的页面传 `enabled: selectedTab == 0`
    func fullSwipeBack(enabled: Bool = true) -> some View {
        background(
            FullSwipeBackInstaller(enabled: enabled)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        )
    }
}
