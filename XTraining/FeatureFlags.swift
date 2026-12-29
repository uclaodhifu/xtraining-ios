import Foundation

// 2026-12-29 用户：上架版和测试版功能要一样。所有功能两边都开。
// isInternal 只区分内容：内部版用完整知识库，上架版用原创知识库（coach-kb.json）。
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

    static let hotTab = false      // 抖音「热门」页（12-18 关掉）
    static let coachChat = true    // 大队长 AI 对话
    static let webSync = true      // 网页版同步码找回
    static let healthLab = true    // 补剂柜 + 体检解读
    static let diet = true         // 饮食热量记录

#if INTERNAL
    static let isInternal = true
#else
    static let isInternal = false
#endif
}
