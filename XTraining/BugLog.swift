import SwiftUI
import UIKit
import UniformTypeIdentifiers

// 问题录制：在「我 → 开始录制问题」点开始，照常操作把问题做一遍，点停止，再把记录发给开发者
// 只记输入过程（点了哪里、哪个页面、按了哪个数字、手写认成了什么、格子变化），不录屏幕，不记照片
// 没在录制时也悄悄留最近 300 条，录制时从「开始」那一刻算起
enum BugLog {
    private static let key = "xt.bugLog2"
    private static let maxLines = 300
    private static let maxRecLines = 3000
    private struct Line: Codable { var t: Double; var s: String }
    private static var lines: [Line] = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([Line].self, from: $0) } ?? []
    private static var pending = false
    static var recording = false     // 录制中：多留一些，数步数
    static var steps = 0

    static func add(_ s: String) {
        let line = Line(t: Date().timeIntervalSince1970, s: s)
        let work = {
            lines.append(line)
            let cap = recording ? maxRecLines : maxLines
            if lines.count > cap { lines.removeFirst(lines.count - cap) }
            if recording { steps += 1 }
            // 攒一下再写，打字时不卡
            if !pending {
                pending = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    pending = false
                    if let d = try? JSONEncoder().encode(lines) { UserDefaults.standard.set(d, forKey: key) }
                }
            }
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }
    static func trim(after start: Date) {
        lines.removeAll { $0.t < start.timeIntervalSince1970 - 0.01 }
    }

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// 记录每一次 HKWorkoutSession 的开始或结束（类型、来源、时间），方便事后排查体能训练图标残留
    static func workoutSession(action: String, type: String, source: String, at date: Date = Date()) {
        let ts = isoFormatter.string(from: date)
        add("HKWorkoutSession \(action) | type=\(type) | source=\(source) | time=\(ts)")
    }

    static var header: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let v = info["CFBundleShortVersionString"] as? String ?? "?"
        let b = info["CFBundleVersion"] as? String ?? "?"
        let mode = ["Numbers Ink", "All Ink", "Keyboard"][min(max(UserDefaults.standard.integer(forKey: InputMode.key), 0), 2)]
        let unit = WU.unit
        let locale = Locale.current.identifier
        let now = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .short)
        return """
        X Training \(v) (\(b)) · iOS \(UIDevice.current.systemVersion) · \(modelName)
        Input: \(mode) · Unit: \(unit) · Locale: \(locale) · \(now)
        """
    }
    // 从 start 开始的记录，时间写成「开始后第几秒」
    static func report(note: String, from start: Date?) -> String {
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let t0 = start?.timeIntervalSince1970 ?? (lines.first?.t ?? 0)
        let body = lines.filter { $0.t >= t0 - 0.01 }.map { l in
            String(format: "%6.1fs  ", l.t - t0) + l.s
        }
        return header + "\nIssue: " + (n.isEmpty ? "(none)" : n) + "\n\n" + (body.isEmpty ? "(no actions recorded)" : body.joined(separator: "\n"))
    }
    // 机型代号，比如 iPhone17,1
    static var modelName: String {
        var u = utsname(); uname(&u)
        return withUnsafeBytes(of: &u.machine) { p in String(decoding: p.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

// 录制状态 + 顶上的红色「录制中」小条（放在单独的窗口里，弹出的页面也盖不住它）
@MainActor final class BugRecorder: ObservableObject {
    static let shared = BugRecorder()
    @Published private(set) var start: Date? = nil
    private(set) var lastStart: Date? = nil
    private var pill: UIWindow? = nil
    var isRecording: Bool { start != nil }

    func begin() {
        let now = Date()
        BugLog.trim(after: now)
        BugLog.steps = 0; BugLog.recording = true
        start = now; lastStart = now
        BugLog.add("▶ Recording started")
        TapSpy.install()
        showPill()
        Haptic.tap()
    }
    func stop() {
        guard start != nil else { return }
        #if INTERNAL
        HitchMonitor.shared.flushIfNeeded()
        #endif
        BugLog.add("■ Recording stopped")
        start = nil; BugLog.recording = false
        pill?.isHidden = true; pill = nil
        Haptic.success()
        // 停下来就弹出「录好了」，写一句问题、发出去
        present(BugReportView(start: lastStart))
    }
    private func showPill() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive })
                ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = UIWindow(windowScene: scene)
        let size = CGSize(width: 224, height: 44)
        let top = scene.windows.first(where: \.isKeyWindow)?.safeAreaInsets.top ?? 50
        w.frame = CGRect(x: (scene.screen.bounds.width - size.width) / 2, y: max(top - 6, 8), width: size.width, height: size.height)
        w.windowLevel = .alert + 1
        let host = UIHostingController(rootView: RecPill().environmentObject(self))
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.backgroundColor = .clear
        w.isHidden = false
        pill = w
    }
    func present<V: View>(_ v: V) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController ?? scene?.windows.first?.rootViewController else { return }
        while let p = top.presentedViewController, !p.isBeingDismissed { top = p }
        top.present(UIHostingController(rootView: v), animated: true)
    }
}

private struct RecPill: View {
    @EnvironmentObject var rec: BugRecorder
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(.white).frame(width: 8, height: 8)
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text("Recording \(clock(ctx.date))").font(.footnote.bold()).monospacedDigit().foregroundStyle(.white)
            }
            Button { rec.stop() } label: {
                Text("Stop").font(.footnote.bold()).foregroundStyle(.red)
                    .padding(.horizontal, 12).padding(.vertical, 5).background(Capsule().fill(.white))
            }
        }
        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6)
        .background(Capsule().fill(Color.red).shadow(color: .red.opacity(0.35), radius: 8, y: 3))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func clock(_ now: Date) -> String {
        let s = Int(now.timeIntervalSince(rec.start ?? now))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// 录制时记下手指点在哪（只记位置和点到的是输入框、手写板还是按钮，不截图）
@MainActor enum TapSpy {
    private static var added = Set<ObjectIdentifier>()
    private final class Del: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive t: UITouch) -> Bool {
            if BugLog.recording, let w = g.view as? UIWindow {
                let p = t.location(in: w)
                let hit = w.hitTest(p, with: nil)
                BugLog.add("Tap (\(Int(p.x)),\(Int(p.y))) \(kind(hit))")
            }
            return false     // 只看不拦，原来的点按照常生效
        }
        private func kind(_ v: UIView?) -> String {
            var x = v
            while let c = x {
                if c is UITextField { return "TextField" }
                if c is UITextView { return "TextView" }
                if String(describing: type(of: c)).contains("PKCanvas") { return "Canvas" }
                if c is UIControl { return "Control" }
                x = c.superview
            }
            return ""
        }
    }
    private static let del = Del()
    static func install() {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for w in scene.windows where w.windowLevel == .normal && !added.contains(ObjectIdentifier(w)) {
                let g = UITapGestureRecognizer()
                g.cancelsTouchesInView = false
                g.delaysTouchesBegan = false
                g.delaysTouchesEnded = false
                g.delegate = del
                w.addGestureRecognizer(g)
                added.insert(ObjectIdentifier(w))
            }
        }
    }
}

// 「我」页面里的入口
struct BugRecordRow: View {
    @ObservedObject private var rec = BugRecorder.shared
    var body: some View {
        Button { rec.isRecording ? rec.stop() : rec.begin() } label: {
            HStack(spacing: 12) {
                Image(systemName: rec.isRecording ? "stop.fill" : "record.circle").font(.subheadline.bold()).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.red))
                VStack(alignment: .leading, spacing: 2) {
                    Text(rec.isRecording ? String(localized: "Stop Recording") : String(localized: "Record a Problem")).foregroundStyle(Color.primary)
                    Text(rec.isRecording ? String(localized: "Stop to review and send the log") : String(localized: "Tap to start, then reproduce the issue step by step")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color(.tertiaryLabel))
            }
        }
    }
}

// 停止后：写一句问题，上传或通过系统分享发给开发者
struct BugReportView: View {
    let start: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var copied = false
    @State private var sending = false
    @State private var done: String? = nil
    @State private var failed = false
    private var text: String { BugLog.report(note: note, from: start) }
    var end = Date()
    private var seconds: Int { Int(end.timeIntervalSince(start ?? end)) }
    var body: some View {
        NavigationStack {
            Form {
                Section("What happened? (Optional)") {
                    TextField("e.g. Typed 12 reps but only 1 appeared", text: $note, axis: .vertical).lineLimit(2...4)
                }
                Section {
                    Text(text).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(60).textSelection(.enabled)
                } header: { Text("Recorded Log") } footer: {
                    Text("Includes only app version, OS, device model, and recorded UI steps. No workouts, photos, or personal info.")
                }
                Section {
                    if let done {
                        Label("Uploaded (ID: \(done)). The developer can view it directly.", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else if failed {
                        Text("Upload failed (unable to reach server). You can share the report directly with the developer below.").font(.footnote).foregroundStyle(.secondary)
                        ShareLink(item: BugFile(text: text), preview: SharePreview("XTraining-Report.txt")) {
                            Text("Share with Developer").bold().foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .listRowBackground(Color.red)
                    } else {
                        Button {
                            sending = true
                            let t = text
                            Task {
                                let id = await BugUpload.send(t)
                                sending = false
                                if let id { done = id; Haptic.success() } else { failed = true }
                            }
                        } label: {
                            HStack {
                                if sending { ProgressView().tint(.white) }
                                Text(sending ? String(localized: "Uploading…") : String(localized: "Upload Report")).bold()
                            }
                            .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(sending)
                        .listRowBackground(Color.red)
                    }
                    Button {
                        UIPasteboard.general.string = text
                        Haptic.success(); copied = true
                    } label: { Text(copied ? String(localized: "Copied") : String(localized: "Copy Report")).frame(maxWidth: .infinity) }
                }
            }
            .navigationTitle(String(localized: "Recorded · \(seconds)s · \(BugLog.steps) steps")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
        }
    }
}

// 上传到服务器；传不上时退回系统分享
enum BugUpload {
    static let urls = [URL(string: "https://api.linshan.cloud/api/upload")!, URL(string: "https://xt-bugs.vercel.app/api/upload")!]
    static func send(_ text: String) async -> String? {
        for u in urls { if let id = await send(text, to: u) { return id } }
        return nil
    }
    static func makeRequest(_ text: String, to url: URL) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.httpMethod = "POST"
        r.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        r.setValue("xtraining", forHTTPHeaderField: "X-App")
        r.setValue(DeviceKeyStore.current(), forHTTPHeaderField: "X-Key")
        r.httpBody = Data(text.utf8)
        return r
    }
    private static func send(_ text: String, to url: URL) async -> String? {
        let r = makeRequest(text, to: url)
        guard let (d, resp) = try? await URLSession.shared.data(for: r),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], j["ok"] as? Bool == true else { return nil }
        return j["id"] as? String ?? "OK"
    }
}

struct BugFile: Transferable {
    let text: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { Data($0.text.utf8) }
            .suggestedFileName("XTraining-Report.txt")
    }
}
