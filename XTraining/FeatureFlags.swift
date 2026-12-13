import Foundation

// 送审版（默认）全关；只有 testflight.yml 选 internal=true 编译时才打开。
// 以后只上 TF 的功能都加在这里的 #if INTERNAL 里。
enum FeatureFlags {
#if INTERNAL
    static let isInternal = true
    static let hotTab = true       // 抖音「热门」页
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

    // 中国大陆区非 INTERNAL 版本关闭所有联网功能（完全离线），其他国家/地区与 INTERNAL 不受影响
    static var races: Bool { !RegionGate.isChinaMainland }      // 赛事 tab 与联网更新
    static var gymGlobe: Bool { !RegionGate.isChinaMainland }   // 打卡地球 + 所有相关上传
    static var bugUpload: Bool { !RegionGate.isChinaMainland }  // 「问题记录」上传按钮
}
