import SwiftUI

// MARK: - 中国大陆区首次启动隐私政策同意状态管理

enum PrivacyConsent {
    static let storageKey = "xt.privacyConsent.v1"

    /// 是否已具备隐私同意（非中国大陆区恒为 true；同意前严禁发任何网络或系统权限请求）
    static var granted: Bool {
        if DemoMode.active {
            if DemoMode.screen == "china-consent" { return false }
            if DemoMode.screen == "china-home" || DemoMode.screen == "china-me" || DemoMode.screen == "china-me-bottom" { return true }
        }
        guard RegionGate.isChinaMainland else { return true }
        return UserDefaults.standard.string(forKey: storageKey) != nil
    }

    static func accept(at date: Date = Date()) {
        let iso = ISO8601DateFormatter().string(from: date)
        UserDefaults.standard.set(iso, forKey: storageKey)
        Task { @MainActor in
            PrivacyConsentStore.shared.refresh()
        }
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        Task { @MainActor in
            PrivacyConsentStore.shared.refresh()
        }
    }
}

@MainActor
final class PrivacyConsentStore: ObservableObject {
    static let shared = PrivacyConsentStore()

    @Published private(set) var isGranted: Bool = PrivacyConsent.granted

    func refresh() {
        let next = PrivacyConsent.granted
        if isGranted != next {
            isGranted = next
        }
    }

    func accept() {
        PrivacyConsent.accept()
        isGranted = PrivacyConsent.granted
    }
}

// MARK: - 首次启动隐私政策同意页（仅中国大陆区未同意时全屏呈现，不可手势关闭）

struct PrivacyConsentView: View {
    @Environment(\.colorScheme) private var scheme
    @State private var showPrivacySafari = false
    @State private var showDisagreeAlert = false

    let onAccept: () -> Void

    private var isZh: Bool { AppLang.isChinese }

    private var bodyAttributedText: AttributedString {
        if isZh {
            var prefix = AttributedString("我们非常重视你的隐私。中国大陆版本中，你的训练、体重、饮食和健康数据只保存在你的手机和你自己的 iCloud 里，不会上传到我们的服务器。请阅读并同意")
            var link = AttributedString("《隐私政策》")
            link.link = LegalLinks.chinaPrivacyURL
            link.foregroundColor = Theme.accent
            var suffix = AttributedString("后开始使用。")
            prefix.append(link)
            prefix.append(suffix)
            return prefix
        } else {
            var prefix = AttributedString("We value your privacy. In the China Mainland edition, your workouts, body weight, diet, and health data stay only on your device and in your personal iCloud, and are never uploaded to our servers. Please read and agree to the ")
            var link = AttributedString("Privacy Policy")
            link.link = LegalLinks.chinaPrivacyURL
            link.foregroundColor = Theme.accent
            var suffix = AttributedString(" to get started.")
            prefix.append(link)
            prefix.append(suffix)
            return prefix
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    // 顶部品牌标识
                    VStack(alignment: .leading, spacing: 16) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Theme.accent.opacity(scheme == .dark ? 0.18 : 0.12))
                                .frame(width: 56, height: 56)
                            Image(systemName: "hand.raised.fill")
                                .font(.system(size: 26, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }

                        Text(isZh ? "欢迎使用 XTraining" : "Welcome to XTraining")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.primary)
                            .accessibilityIdentifier("privacyConsentTitle")
                    }
                    .padding(.top, 32)

                    // 正文卡片
                    VStack(alignment: .leading, spacing: 16) {
                        Text(bodyAttributedText)
                            .font(.system(size: 16))
                            .lineSpacing(5)
                            .foregroundStyle(.primary)
                            .environment(\.openURL, OpenURLAction { _ in
                                showPrivacySafari = true
                                return .handled
                            })

                        Divider()

                        // 可点击的《隐私政策》入口（明确可点，打开 SFSafariViewController）
                        Button {
                            Haptic.tap()
                            showPrivacySafari = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.text")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(Theme.accent)
                                Text(isZh ? "阅读《隐私政策》（中国大陆版本说明）" : "Read Privacy Policy (China Mainland)")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(Theme.accent)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("privacyConsentPolicyLink")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(.secondarySystemGroupedBackground))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.10 : 0.06), lineWidth: 0.5)
                    )

                    // 简明本地存储要点
                    VStack(alignment: .leading, spacing: 16) {
                        consentHighlightRow(
                            icon: "iphone",
                            title: isZh ? "数据保存在本机与个人 iCloud" : "Stored on Device & Personal iCloud",
                            detail: isZh ? "训练记录、体重与健康数据不会上传至我们的服务器。" : "Your logs and health data are never uploaded to our servers."
                        )
                        consentHighlightRow(
                            icon: "lock.shield",
                            title: isZh ? "按需请求系统权限" : "Permissions Requested Only When Needed",
                            detail: isZh ? "同意后才会按你的操作请求 Apple 健康或提醒权限。" : "Apple Health and reminder permissions are only asked when you use them."
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(.secondarySystemGroupedBackground))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.10 : 0.06), lineWidth: 0.5)
                    )
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }

            // 底部按钮区（主按钮全宽高 50，圆角 16；次按钮不同意）
            VStack(spacing: 8) {
                Button {
                    Haptic.success()
                    onAccept()
                } label: {
                    Text(isZh ? "同意并继续" : "Agree and Continue")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : .white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Theme.accent)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("privacyConsentAcceptButton")

                Button {
                    Haptic.tap()
                    showDisagreeAlert = true
                } label: {
                    Text(isZh ? "不同意" : "Disagree")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("privacyConsentDisagreeButton")
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .interactiveDismissDisabled(true)
        .sheet(isPresented: $showPrivacySafari) {
            SafariSheet(url: LegalLinks.chinaPrivacyURL)
                .ignoresSafeArea()
        }
        .alert(
            isZh ? "提示" : "Notice",
            isPresented: $showDisagreeAlert
        ) {
            Button(isZh ? "再看看" : "Review Again", role: .cancel) {}
        } message: {
            Text(
                isZh
                    ? "需要同意隐私政策才能使用 XTraining。你可以稍后再决定。"
                    : "You need to agree to the Privacy Policy to use XTraining. You can decide later."
            )
        }
    }

    private func consentHighlightRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 24, height: 24)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
