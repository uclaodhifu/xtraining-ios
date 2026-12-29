import AVFoundation
import SwiftUI

// 全 App 的动作图：灰色 3D 人 + 红色发力肌肉（free-exercise-3d，CC0）。
// 白天、夜间各一套循环视频和封面，文件名 <slug>-light.mp4 / <slug>-dark.jpg；没有视频的动作用部位占位图标。

struct ExerciseArtItem: Decodable, Hashable {
    let id: String          // 文件名前缀
    let name: String        // 和动作库 / 历史记录里的中文名一致
}

enum ExerciseArtLib {
    private static let data: Data = Bundle.main.url(forResource: "ex3d", withExtension: "json").flatMap { try? Data(contentsOf: $0) } ?? Data()

    static let byName: [String: ExerciseArtItem] = {
        let list = (try? JSONDecoder().decode([ExerciseArtItem].self, from: data)) ?? []
        return Dictionary(list.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    }()

    /// 同一份 json 里的名字、部位、器械、要领、别名，给动作库用
    static let library: [LibEx] = (try? JSONDecoder().decode([LibEx].self, from: data)) ?? []

    static func item(for name: String) -> ExerciseArtItem? {
        if let hit = byName[name] { return hit }
        guard let lib = ExerciseLib.find(name) else { return nil }
        return byName[lib.name]
    }

    static func url(_ item: ExerciseArtItem, dark: Bool, video: Bool) -> URL? {
        Bundle.main.url(forResource: "\(item.id)-\(dark ? "dark" : "light")", withExtension: video ? "mp4" : "jpg")
    }

    private static let posters = NSCache<NSString, UIImage>()

    static func poster(_ item: ExerciseArtItem, dark: Bool) -> UIImage? {
        guard let url = url(item, dark: dark, video: false) else { return nil }
        let key = url.lastPathComponent as NSString
        if let img = posters.object(forKey: key) { return img }
        guard let img = UIImage(contentsOfFile: url.path) else { return nil }
        posters.setObject(img, forKey: key)
        return img
    }

    /// 画面底色（白天 #ECEDEA，夜间 #1C1C1E），卡片用同一个颜色就看不出接缝
    static func background(dark: Bool) -> Color { dark ? Color(hex: 0x1C1C1E) : Color(hex: 0xECEDEA) }
}

/// 动作小图：列表、首页、选动作、小结都用它
struct ExercisePoster: View {
    let name: String
    var initialSize: CGFloat = 15
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        if let custom = CustomExerciseStore.poster(for: name) {
            Color.clear.overlay { Image(uiImage: custom).resizable().scaledToFill() }.clipped()
        } else if let item = ExerciseArtLib.item(for: name), let img = ExerciseArtLib.poster(item, dark: dark) {
            ExerciseArtLib.background(dark: dark)
                .overlay { Image(uiImage: img).resizable().scaledToFill() }
                .clipped()
        } else if let lib = ExerciseLib.find(name), let motion = ExerciseMotionLib.motion(for: lib) {
            ExerciseThumb(motion: motion)
        } else {
            let part = ExerciseLib.find(name)?.part ?? Parts.of(name)
            Text(part.map { String(DataVocab.part($0).prefix(1)) } ?? String(DataVocab.exercise(name).prefix(1)))
                .font(.system(size: initialSize, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(HomeChipColor.surface)
        }
    }
}

/// 循环播放的动作视频：静音、不打断正在放的音乐；减弱动态效果时只显示封面
struct ExerciseLoop: View {
    let name: String
    /// 记录页里人直接站在页面上，不要方框
    var floating = false
    var playing = true
    var rate: Float = 1
    var fill = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let url = CustomExerciseStore.videoURL(for: name)
            ?? ExerciseArtLib.item(for: name).flatMap { ExerciseArtLib.url($0, dark: dark, video: true) }
        let custom = CustomExerciseStore.videoURL(for: name) != nil
        Group {
            if let url, !Motion.reduce {
                LoopPlayer(url: url, playing: playing, fill: custom || fill, rate: rate)
                    .background { ExercisePoster(name: name, initialSize: 44) }
                    .id(url)
            } else {
                ExercisePoster(name: name, initialSize: 44)
            }
        }
        .modifier(FloatingFigure(on: floating && !custom, dark: dark))
        .accessibilityHidden(true)
    }
}

/// 把视频的底色融进页面：四周渐隐，看不出方框
private struct FloatingFigure: ViewModifier {
    let on: Bool
    let dark: Bool

    func body(content: Content) -> some View {
        if on {
            content
                .mask {
                    // 半径跟着框走，在碰到边之前就淡完，不然会露出方框的直边
                    GeometryReader { g in
                        RadialGradient(
                            stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.66), .init(color: .clear, location: 1)],
                            center: .center, startRadius: 0, endRadius: min(g.size.width, g.size.height) / 2
                        )
                    }
                }
        } else {
            content
        }
    }
}

struct LoopPlayer: UIViewRepresentable {
    let url: URL
    var playing = true
    var fill = false
    var rate: Float = 1

    final class PlayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        let player = AVQueuePlayer()
        var looper: AVPlayerLooper?
        var wantsPlay = true
        var rate: Float = 1
        private var token: NSObjectProtocol?

        func load(_ url: URL, fill: Bool) {
            backgroundColor = .clear
            isUserInteractionEnabled = false
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.allowsExternalPlayback = false
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            playerLayer.player = player
            playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
            token = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.apply() }
        }

        func apply() {
            if wantsPlay, window != nil { player.playImmediately(atRate: rate) } else { player.pause() }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        deinit { if let token { NotificationCenter.default.removeObserver(token) } }
    }

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.wantsPlay = playing
        v.rate = rate
        v.load(url, fill: fill)
        return v
    }

    func updateUIView(_ v: PlayerView, context: Context) {
        guard v.wantsPlay != playing || v.rate != rate else { return }
        v.wantsPlay = playing
        v.rate = rate
        v.apply()
    }

    static func dismantleUIView(_ v: PlayerView, coordinator: ()) {
        v.player.pause()
        v.looper?.disableLooping()
        v.playerLayer.player = nil
    }
}
