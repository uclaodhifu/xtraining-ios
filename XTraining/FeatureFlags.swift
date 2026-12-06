import Foundation

// 上架 App Store 功能开关（代码保留，后续版本需要时再开启）
enum FeatureFlags {
    static let hotTab = false      // 抖音「热门」页（第三方内容，上架版关闭）
    static let coachChat = false   // 大队长 AI 对话（保留训练页像素小人，对话暂关）
    static let webSync = false     // 网页版同步码/网站密码找回（审核员无法使用）
}
