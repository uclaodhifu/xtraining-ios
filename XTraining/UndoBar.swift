import SwiftUI
import UIKit

/// 通用撤销项（记录页删组/删动作、以及后续首页/饮食/补剂撤销共用）
struct UndoItem: Identifiable {
    let id = UUID()
    let message: String
    let restore: () -> Void
}

/// 底部浮动的撤销胶囊：左边文案，右边强调色「撤销」；5 秒后自动消失（旁白开启时 10 秒）
struct UndoBar: View {
    @Binding var item: UndoItem?
    @Environment(\.colorScheme) private var colorScheme

    static var displayDuration: Duration {
        if DemoMode.active { return .seconds(30) }
        return UIAccessibility.isVoiceOverRunning ? .seconds(10) : .seconds(5)
    }

    var body: some View {
        let dark = (colorScheme == .dark)
        Group {
            if let current = item {
                HStack(spacing: 12) {
                    Text(current.message)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 8)

                    Button {
                        Haptic.tap()
                        let restore = current.restore
                        dismiss()
                        restore()
                    } label: {
                        Text(String(localized: "Undo"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 6)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("undoBarButton")
                }
                .padding(.leading, 18)
                .padding(.trailing, 10)
                .frame(minHeight: 48)
                .background(
                    Capsule()
                        .fill(dark ? Theme.darkCardBase : Color.white)
                        .overlay(
                            Capsule().strokeBorder(
                                Color.primary.opacity(dark ? 0.14 : 0.08),
                                lineWidth: 0.5
                            )
                        )
                        .shadow(color: Color.black.opacity(dark ? 0.35 : 0.10), radius: 12, y: 4)
                )
                .padding(.horizontal, 16)
                .accessibilityIdentifier("undoBar")
                .transition(Motion.reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .task(id: current.id) {
                    try? await Task.sleep(for: Self.displayDuration)
                    guard !Task.isCancelled else { return }
                    if item?.id == current.id {
                        dismiss()
                    }
                }
            }
        }
        .animation(
            Motion.reduce ? .easeOut(duration: 0.18) : .spring(response: 0.32, dampingFraction: 0.82),
            value: item?.id
        )
    }

    private func dismiss() {
        if Motion.reduce {
            withAnimation(.easeOut(duration: 0.18)) { item = nil }
        } else {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) { item = nil }
        }
    }
}
