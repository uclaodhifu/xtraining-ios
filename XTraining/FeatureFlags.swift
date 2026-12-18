import Foundation

// 送审版（默认）全关；只有 testflight.yml 选 internal=true 编译时才打开。
// 以后只上 TF 的功能都加在这里的 #if INTERNAL 里。
enum FeatureFlags {
    // 2026.12.13 新界面与新能力（送审版与内部版均开启，统一由 FeatureFlags 管理）
    static let newPalette = true
    static let homeTopWeatherMood = true
    static let habitTracker = true
    static let progressRedesign = true
    static let workoutMusic = true
    static let cardioWatch = true
    // 2026.12.18 用户：赛事、热门大家觉得没用，两个页面都关掉（代码保留，改回 true 可恢复）
    static let racesTab = false

#if INTERNAL
    static let isInternal = true
    static let hotTab = false      // 抖音「热门」页（12-18 关掉）
    static let coachChat = true    // 大队长 AI 对话（用完整知识库 v6）
    static let webSync = true      // 网页版同步码找回
    static let coach2 = true       // 二队长（还没做，先占位；没做之前不要引用）
    static let healthLab = true    // 补剂柜 + 体检解读（TF 内部版启用，上架版保持 false）
    static let diet = true         // 饮食热量记录（TF 内部版启用，上架版保持 false）
#else
    static let isInternal = false
    static let hotTab = false
    static let coachChat = false
    static let webSync = false
    static let coach2 = false
    static let healthLab = false
    static let diet = false
#endif
}
