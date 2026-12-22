import SwiftUI
import UIKit

enum SwipeReleaseOutcome: Equatable {
    case delete
    case open
    case close
}

enum SwipeToDeleteLogic {
    static func outcome(
        state: UIGestureRecognizer.State,
        pulled: CGFloat,
        rowWidth: CGFloat,
        velocityX: CGFloat,
        revealWidth: CGFloat = 84,
        fullDeleteRatio: CGFloat = 0.55
    ) -> SwipeReleaseOutcome {
        guard state == .ended else { return .close }
        if rowWidth > 0 && pulled >= rowWidth * fullDeleteRatio {
            return .delete
        }
        if pulled >= revealWidth || (velocityX < -500 && pulled >= revealWidth * 0.5) {
            return .open
        }
        return .close
    }
}

/// 供 `ScrollView` 内列表行使用的左滑删除修饰器（UIKit `UIPanGestureRecognizer` 判定方向，不抢上下滚动与长按拖动）
struct SwipeToDeleteModifier<ID: Hashable>: ViewModifier {
    let id: ID
    @Binding var openID: ID?
    var enabled: Bool = true
    var cornerRadius: CGFloat = 12
    var deleteTitle: String = String(localized: "Delete")
    var actionLabel: String
    let onDelete: () -> Void

    @State private var offset: CGFloat = 0
    @State private var rowWidth: CGFloat = 320

    private let revealWidth: CGFloat = 84
    private let fullDeleteRatio: CGFloat = 0.55

    private var isOpen: Bool { openID == id }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let revealed = max(0, -offset)
        let fullArmed = rowWidth > 0 && revealed >= rowWidth * fullDeleteRatio

        ZStack(alignment: .trailing) {
            if revealed > 0.5 {
                Button(role: .destructive) {
                    performDelete()
                } label: {
                    HStack {
                        if !fullArmed { Spacer(minLength: 0) }
                        Text(deleteTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                            .frame(minWidth: revealWidth)
                        if fullArmed { Spacer(minLength: 0) }
                    }
                    .frame(width: max(revealWidth, revealed))
                    .frame(maxHeight: .infinity)
                    .background(Color(.systemRed))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("swipeDeleteButton")
            }

            content
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .overlay {
                    if isOpen {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { close() }
                    }
                }
                .offset(x: offset)
                .background(
                    GeometryReader { g in
                        Color.clear
                            .onAppear {
                                if g.size.width > 0 { rowWidth = g.size.width }
                            }
                            .onChange(of: g.size.width) { _, w in
                                if w > 0 { rowWidth = w }
                            }
                    }
                )
        }
        .clipShape(shape)
        .background(
            SwipePanBridge(
                enabled: enabled,
                isOpen: isOpen,
                revealWidth: revealWidth,
                fullDeleteRatio: fullDeleteRatio,
                rowWidth: rowWidth,
                onWillBegin: {
                    if openID != nil && openID != id {
                        openID = nil
                    }
                },
                onScrollBegan: {
                    if isOpen { close() }
                },
                onOffsetChanged: { newOffset in
                    offset = newOffset
                },
                onEnded: { finalOffset, velocityX in
                    handleEnd(finalOffset: finalOffset, velocityX: velocityX)
                },
                onCancelled: {
                    close()
                }
            )
        )
        .onAppear {
            if openID == id && offset == 0 {
                offset = -revealWidth
            }
        }
        .onChange(of: openID) { _, newID in
            if newID == id && offset == 0 {
                withSwipeAnimation {
                    offset = -revealWidth
                }
            } else if newID != id && offset != 0 {
                animateReset()
            }
        }
        .onChange(of: enabled) { _, ok in
            if !ok, offset != 0 || isOpen {
                close()
            }
        }
        .accessibilityAction(named: actionLabel) {
            performDelete()
        }
    }

    private func handleEnd(finalOffset: CGFloat, velocityX: CGFloat) {
        let pulled = max(0, -finalOffset)
        switch SwipeToDeleteLogic.outcome(
            state: .ended,
            pulled: pulled,
            rowWidth: rowWidth,
            velocityX: velocityX,
            revealWidth: revealWidth,
            fullDeleteRatio: fullDeleteRatio
        ) {
        case .delete:
            performDelete()
        case .open:
            openID = id
            withSwipeAnimation {
                offset = -revealWidth
            }
        case .close:
            close()
        }
    }

    private func close() {
        if openID == id { openID = nil }
        animateReset()
    }

    private func animateReset() {
        withSwipeAnimation {
            offset = 0
        }
    }

    private func performDelete() {
        if openID == id { openID = nil }
        offset = 0
        onDelete()
    }

    private func withSwipeAnimation(_ updates: () -> Void) {
        if Motion.reduce {
            withAnimation(.easeOut(duration: 0.16), updates)
        } else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.84), updates)
        }
    }
}

extension View {
    func swipeToDelete<ID: Hashable>(
        id: ID,
        openID: Binding<ID?>,
        enabled: Bool = true,
        cornerRadius: CGFloat = 12,
        deleteTitle: String = String(localized: "Delete"),
        actionLabel: String,
        onDelete: @escaping () -> Void
    ) -> some View {
        modifier(
            SwipeToDeleteModifier(
                id: id,
                openID: openID,
                enabled: enabled,
                cornerRadius: cornerRadius,
                deleteTitle: deleteTitle,
                actionLabel: actionLabel,
                onDelete: onDelete
            )
        )
    }
}

// MARK: - UIKit Pan Bridge

private struct SwipePanBridge: UIViewRepresentable {
    let enabled: Bool
    let isOpen: Bool
    let revealWidth: CGFloat
    let fullDeleteRatio: CGFloat
    let rowWidth: CGFloat
    let onWillBegin: () -> Void
    let onScrollBegan: () -> Void
    let onOffsetChanged: (CGFloat) -> Void
    let onEnded: (CGFloat, CGFloat) -> Void
    let onCancelled: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.onAttach = { [weak coordinator = context.coordinator] anchor in
            coordinator?.attachIfNeeded(to: anchor)
        }
        view.onDetach = { [weak coordinator = context.coordinator] in
            coordinator?.detach()
        }
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.attachIfNeeded(to: uiView)
    }

    static func dismantleUIView(_ uiView: AnchorView, coordinator: Coordinator) {
        uiView.onAttach = nil
        uiView.onDetach = nil
        coordinator.detach()
    }

    final class AnchorView: UIView {
        var onAttach: ((UIView) -> Void)?
        var onDetach: (() -> Void)?

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            if newWindow == nil {
                onDetach?()
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                onAttach?(self)
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if window != nil {
                onAttach?(self)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: SwipePanBridge
        private weak var anchorView: UIView?
        private weak var hostView: UIView?
        private weak var scrollView: UIScrollView?
        private var pan: UIPanGestureRecognizer?
        private var baseOffset: CGFloat = 0
        private var crossedFullDelete = false

        init(_ parent: SwipePanBridge) {
            self.parent = parent
        }

        func attachIfNeeded(to anchor: UIView) {
            anchorView = anchor
            guard anchor.window != nil else { return }
            let targetScroll = nearestScrollView(from: anchor)
            let targetHost: UIView? = targetScroll ?? anchor.superview
            guard let targetHost else { return }

            if hostView !== targetHost {
                detach()
                let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
                recognizer.delegate = self
                recognizer.cancelsTouchesInView = true
                recognizer.delaysTouchesBegan = false
                recognizer.delaysTouchesEnded = false
                targetHost.addGestureRecognizer(recognizer)
                hostView = targetHost
                pan = recognizer
                if let targetScroll {
                    targetScroll.panGestureRecognizer.addTarget(self, action: #selector(handleScrollPan(_:)))
                    scrollView = targetScroll
                }
            }
        }

        func detach() {
            if let pan, let hostView {
                hostView.removeGestureRecognizer(pan)
            }
            if let scrollView {
                scrollView.panGestureRecognizer.removeTarget(self, action: #selector(handleScrollPan(_:)))
            }
            pan = nil
            hostView = nil
            scrollView = nil
        }

        private func nearestScrollView(from view: UIView) -> UIScrollView? {
            var cursor = view.superview
            while let current = cursor {
                if let sv = current as? UIScrollView {
                    return sv
                }
                cursor = current.superview
            }
            return nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard parent.enabled,
                  let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let anchor = anchorView,
                  anchor.window != nil,
                  !anchor.bounds.isEmpty else {
                return false
            }
            let location = pan.location(in: anchor)
            guard anchor.bounds.contains(location) else {
                return false
            }
            let velocity = pan.velocity(in: anchor)
            guard abs(velocity.x) > abs(velocity.y) * 1.5 else {
                return false
            }
            if !parent.isOpen && velocity.x >= 0 {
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
            if let scrollView, otherGestureRecognizer === scrollView.panGestureRecognizer {
                return true
            }
            return false
        }

        @objc private func handleScrollPan(_ recognizer: UIPanGestureRecognizer) {
            if recognizer.state == .began, parent.isOpen {
                parent.onScrollBegan()
            }
        }

        @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard let anchor = anchorView else { return }
            let width = max(1, parent.rowWidth > 0 ? parent.rowWidth : anchor.bounds.width)
            let tx = recognizer.translation(in: anchor).x

            switch recognizer.state {
            case .began:
                baseOffset = parent.isOpen ? -parent.revealWidth : 0
                crossedFullDelete = false
                parent.onWillBegin()
            case .changed:
                let clamped = min(0, max(-width, baseOffset + tx))
                let armed = -clamped >= width * parent.fullDeleteRatio
                if armed && !crossedFullDelete {
                    crossedFullDelete = true
                    Haptic.tap(.medium)
                } else if !armed && crossedFullDelete {
                    crossedFullDelete = false
                }
                parent.onOffsetChanged(clamped)
            case .ended:
                let clamped = min(0, max(-width, baseOffset + tx))
                let vx = recognizer.velocity(in: anchor).x
                crossedFullDelete = false
                parent.onEnded(clamped, vx)
            case .cancelled, .failed:
                crossedFullDelete = false
                parent.onCancelled()
            default:
                break
            }
        }
    }
}
