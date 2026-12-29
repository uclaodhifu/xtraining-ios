import Foundation

// MARK: - Language & Locale Detection

enum AppLang {
    /// 系统语言为中文时返回 true，其他语言一律返回 false（默认英文）
    static var isChinese: Bool {
        let preferred = Bundle.main.preferredLocalizations.first
            ?? Locale.preferredLanguages.first
            ?? "en"
        return preferred.lowercased().hasPrefix("zh")
    }

    static var locale: Locale {
        Locale.current
    }
}

// MARK: - Data Vocabulary Display Translation (Storage stays unchanged in original ID/Chinese)

enum DataVocab {
    // 训练部位：存储 key（中文）→ 英文显示名
    static let partEnglishMap: [String: String] = [
        "胸": "Chest",
        "肩": "Shoulders",
        "背": "Back",
        "腿": "Legs",
        "手臂": "Arms",
        "腹肌": "Abs",
        "有氧": "Cardio",
        "休息": "Rest Day",
        "休息日": "Rest Day",
    ]

    static func partEnglish(_ raw: String) -> String {
        partEnglishMap[raw] ?? raw
    }

    static func part(_ raw: String) -> String {
        switch raw {
        case "胸": return String(localized: "Chest")
        case "肩": return String(localized: "Shoulders")
        case "背": return String(localized: "Back")
        case "腿": return String(localized: "Legs")
        case "手臂": return String(localized: "Arms")
        case "腹肌": return String(localized: "Abs")
        case "有氧": return String(localized: "Cardio")
        case "休息", "休息日": return String(localized: "Rest Day")
        default: return raw
        }
    }

    static func partsJoined(_ parts: [String], separator: String = " + ") -> String {
        parts.map { part($0) }.joined(separator: separator)
    }

    // 感受 / Mood (0...4)
    static let moodEnglishList = ["Exhausted", "Meh", "Okay", "Good", "On Fire"]

    static func mood(_ index: Int) -> String {
        switch index {
        case 0: return String(localized: "Exhausted")
        case 1: return String(localized: "Meh")
        case 2: return String(localized: "Okay")
        case 3: return String(localized: "Good")
        case 4: return String(localized: "On Fire")
        default: return ""
        }
    }

    // 饮食项
    static func meal(_ key: String) -> String {
        switch key {
        case "早餐": return String(localized: "Breakfast")
        case "午餐": return String(localized: "Lunch")
        case "晚餐": return String(localized: "Dinner")
        case "加餐": return String(localized: "Snack")
        case "练前": return String(localized: "Pre-Workout")
        case "练后": return String(localized: "Post-Workout")
        default: return key
        }
    }

    // 全部动作库 + 常用动作（存储中文名 → 健身圈通用英文名）
    static let exerciseEnglishMap: [String: String] = [
        // 胸 Chest
        "卧推": "Bench Press",
        "上斜卧推": "Incline Bench Press",
        "哑铃卧推": "Dumbbell Bench Press",
        "蝴蝶机夹胸": "Pec Deck Fly",
        "双杠臂屈伸": "Chest Dip",
        "绳索夹胸": "Cable Crossover",
        "俯卧撑": "Push-Up",
        "下斜卧推": "Decline Bench Press",
        "哑铃飞鸟": "Dumbbell Fly",
        "飞鸟": "Dumbbell Fly",
        "史密斯卧推": "Smith Machine Bench Press",
        "挂片上斜推胸": "Plate-Loaded Incline Chest Press",
        // 肩 Shoulders
        "推举": "Overhead Press",
        "哑铃推举": "Dumbbell Shoulder Press",
        "侧平举": "Lateral Raise",
        "面拉": "Face Pull",
        "反向飞鸟": "Reverse Fly",
        "前平举": "Front Raise",
        "绳索侧平举": "Cable Lateral Raise",
        "阿诺德推举": "Arnold Press",
        "耸肩": "Shrug",
        // 背 Back
        "引体向上": "Pull-Up",
        "高位下拉": "Lat Pulldown",
        "杠铃划船": "Barbell Row",
        "坐姿划船": "Seated Cable Row",
        "硬拉": "Deadlift",
        "单臂哑铃划船": "Single-Arm Dumbbell Row",
        "单臂下拉": "Single-Arm Lat Pulldown",
        "T杠划船": "T-Bar Row",
        "直臂下拉": "Straight-Arm Pulldown",
        "山羊挺身": "Back Extension",
        // 腿 Legs
        "深蹲": "Squat",
        "腿举": "Leg Press",
        "罗马尼亚硬拉": "Romanian Deadlift",
        "臀推": "Hip Thrust",
        "腿弯举": "Leg Curl",
        "腿屈伸": "Leg Extension",
        "保加利亚分腿蹲": "Bulgarian Split Squat",
        "提踵": "Calf Raise",
        "哈克深蹲": "Hack Squat",
        "箭步蹲": "Lunge",
        "前蹲": "Front Squat",
        // 手臂 Arms
        "二头弯举": "Bicep Curl",
        "锤式弯举": "Hammer Curl",
        "三头下压": "Triceps Pushdown",
        "窄距卧推": "Close-Grip Bench Press",
        "过头臂屈伸": "Overhead Triceps Extension",
        "牧师凳弯举": "Preacher Curl",
        "弯举": "Bicep Curl",
        "颈后臂屈伸": "Overhead Triceps Extension",
        "仰卧上拉": "Dumbbell Pullover",
        // 腹肌 Abs
        "卷腹": "Crunch",
        "悬垂举腿": "Hanging Leg Raise",
        "平板支撑": "Plank",
        "健腹轮": "Ab Wheel Rollout",
        "绳索卷腹": "Cable Crunch",
        "俄罗斯转体": "Russian Twist",
        // 有氧 Cardio
        "跑步": "Running",
        "快走": "Brisk Walk",
        "单车": "Cycling",
        "椭圆机": "Elliptical",
        "划船机": "Rowing Machine",
        "跳绳": "Jump Rope",
        "爬楼机": "Stair Climber",
        "游泳": "Swimming",
    ]

    // 反向映射（英文常用名/缩写 → 标准中文存储名，便于识别部位与匹配动作库）
    static let englishToChineseExercise: [String: String] = {
        var m: [String: String] = [:]
        for (zh, en) in exerciseEnglishMap {
            m[en.lowercased()] = zh
        }
        // 常见英文简写别名
        m["bench"] = "卧推"
        m["barbell bench"] = "卧推"
        m["barbell bench press"] = "卧推"
        m["incline bench"] = "上斜卧推"
        m["db bench"] = "哑铃卧推"
        m["db bench press"] = "哑铃卧推"
        m["pec deck"] = "蝴蝶机夹胸"
        m["dips"] = "双杠臂屈伸"
        m["dip"] = "双杠臂屈伸"
        m["pushup"] = "俯卧撑"
        m["pushups"] = "俯卧撑"
        m["push-ups"] = "俯卧撑"
        m["ohp"] = "推举"
        m["shoulder press"] = "推举"
        m["military press"] = "推举"
        m["db shoulder press"] = "哑铃推举"
        m["lat raise"] = "侧平举"
        m["lateral raises"] = "侧平举"
        m["rear delt fly"] = "反向飞鸟"
        m["pullup"] = "引体向上"
        m["pullups"] = "引体向上"
        m["pull-ups"] = "引体向上"
        m["chin-up"] = "引体向上"
        m["chin-ups"] = "引体向上"
        m["pulldown"] = "高位下拉"
        m["bb row"] = "杠铃划船"
        m["bent over row"] = "杠铃划船"
        m["cable row"] = "坐姿划船"
        m["seated row"] = "坐姿划船"
        m["dl"] = "硬拉"
        m["rdl"] = "罗马尼亚硬拉"
        m["barbell squat"] = "深蹲"
        m["back squat"] = "深蹲"
        m["squats"] = "深蹲"
        m["leg curls"] = "腿弯举"
        m["leg extensions"] = "腿屈伸"
        m["calf raises"] = "提踵"
        m["biceps curl"] = "二头弯举"
        m["curls"] = "二头弯举"
        m["tricep pushdown"] = "三头下压"
        m["triceps extension"] = "过头臂屈伸"
        m["close grip bench"] = "窄距卧推"
        m["crunches"] = "卷腹"
        m["run"] = "跑步"
        m["walk"] = "快走"
        m["bike"] = "单车"
        m["swim"] = "游泳"
        return m
    }()

    /// 返回动作的英文名（始终返回英文，供 YouTube 搜索与单元测试使用）
    static func exerciseEnglish(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = exerciseEnglishMap[trimmed] ?? ExerciseLib.englishByName[trimmed] { return exact }
        return trimmed
    }

    /// 显示动作名：中文界面显示原文，英文界面将中文标准动作译成通用英文名（用户自填英文原样保留）
    static func exercise(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if AppLang.isChinese { return trimmed }
        if let exact = exerciseEnglishMap[trimmed] ?? ExerciseLib.englishByName[trimmed] { return exact }
        return trimmed
    }

    /// 构造动作的 YouTube 教学搜索链接
    static func youtubeSearchURL(for exerciseName: String) -> URL? {
        let en = exerciseEnglish(exerciseName)
        let query = (en + " form")
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)?
            .replacingOccurrences(of: "%20", with: "+") ?? ""
        return URL(string: "https://www.youtube.com/results?search_query=\(query)")
    }

    // 城市与国家英文/拼音映射（打卡地球 & 赛事）
    static let cityEnglishMap: [String: String] = [
        "北京": "Beijing", "上海": "Shanghai", "广州": "Guangzhou", "深圳": "Shenzhen",
        "成都": "Chengdu", "重庆": "Chongqing", "西安": "Xi'an", "武汉": "Wuhan",
        "哈尔滨": "Harbin", "沈阳": "Shenyang", "长春": "Changchun", "乌鲁木齐": "Urumqi",
        "拉萨": "Lhasa", "昆明": "Kunming", "大理": "Dali", "南宁": "Nanning",
        "贵阳": "Guiyang", "长沙": "Changsha", "南昌": "Nanchang", "杭州": "Hangzhou",
        "南京": "Nanjing", "合肥": "Hefei", "福州": "Fuzhou", "厦门": "Xiamen",
        "郑州": "Zhengzhou", "济南": "Jinan", "青岛": "Qingdao", "天津": "Tianjin",
        "石家庄": "Shijiazhuang", "太原": "Taiyuan", "呼和浩特": "Hohhot", "兰州": "Lanzhou",
        "西宁": "Xining", "银川": "Yinchuan", "海口": "Haikou", "三亚": "Sanya",
        "台北": "Taipei", "香港": "Hong Kong", "澳门": "Macau", "大连": "Dalian",
        "苏州": "Suzhou", "宁波": "Ningbo", "东莞": "Dongguan", "佛山": "Foshan",
        "珠海": "Zhuhai", "台湾": "Taiwan", "衢州": "Quzhou", "濮阳": "Puyang",
        "东京": "Tokyo", "首尔": "Seoul", "新加坡": "Singapore", "曼谷": "Bangkok",
        "乌兰巴托": "Ulaanbaatar", "大阪": "Osaka", "河内": "Hanoi", "马尼拉": "Manila",
        "吉隆坡": "Kuala Lumpur", "新德里": "New Delhi", "迪拜": "Dubai", "莫斯科": "Moscow",
        "伦敦": "London", "巴黎": "Paris", "柏林": "Berlin", "罗马": "Rome",
        "纽约": "New York", "洛杉矶": "Los Angeles", "旧金山": "San Francisco", "温哥华": "Vancouver",
        "多伦多": "Toronto", "悉尼": "Sydney", "墨尔本": "Melbourne", "圣保罗": "São Paulo",
        "科威特城": "Kuwait City", "拉斯维加斯": "Las Vegas", "新泽西": "New Jersey",
        "查塔努加": "Chattanooga", "奥克兰": "Auckland", "罗马尼亚": "Romania",
        "卡尔卡韦卢什": "Carcavelos", "劳伦斯维尔": "Lawrenceville", "泰国": "Thailand",
        "檀香山": "Honolulu", "劳德代尔堡": "Fort Lauderdale", "葡萄牙": "Portugal",
        "马德里": "Madrid", "西班牙": "Spain", "联合城": "Union City", "利雅得": "Riyadh",
        "南非": "South Africa", "坎皮纳斯": "Campinas", "施韦夏特": "Schwechat",
        "阿根廷": "Argentina", "孟买": "Mumbai", "哥伦布": "Columbus",
    ]

    static let countryEnglishMap: [String: String] = [
        "美国": "USA", "科威特": "Kuwait", "罗马尼亚": "Romania", "巴西": "Brazil",
        "西班牙": "Spain", "葡萄牙": "Portugal", "印度": "India", "阿根廷": "Argentina",
        "南非": "South Africa", "奥地利": "Austria", "新西兰": "New Zealand",
        "沙特阿拉伯": "Saudi Arabia", "泰国": "Thailand", "中国台湾": "Taiwan", "中国": "China",
    ]

    static func city(_ raw: String) -> String {
        if AppLang.isChinese { return raw }
        if let mapped = cityEnglishMap[raw] { return mapped }
        for (zh, en) in cityEnglishMap where raw.hasPrefix(zh) { return en }
        return raw
    }

    static func country(_ raw: String) -> String {
        if AppLang.isChinese { return raw }
        return countryEnglishMap[raw] ?? raw
    }

    static func raceLevel(_ raw: String) -> String {
        if AppLang.isChinese { return raw }
        switch raw {
        case "资格赛": return "Pro Qualifier"
        case "奖金赛": return "Cash Prize Show"
        case "IFBB 职业赛": return "IFBB Pro Show"
        case "IFBB 自然职业赛": return "IFBB Natural Pro"
        case "IFBB 顶级职业赛": return "IFBB Major Pro"
        case "世界最高水平": return "World Championship"
        default: return raw
        }
    }

    static func raceDivisions(_ raw: String) -> String {
        if AppLang.isChinese { return raw }
        var s = raw
        let pairs: [(String, String)] = [
            ("自然健美各组", "Natural Divisions"),
            ("健美、健体各组", "Bodybuilding & Physique"),
            ("全部职业组别", "All Pro Divisions"),
            ("各组别", "All Divisions"),
            ("男子健美", "Men's Open"),
            ("212 健美", "212 Bodybuilding"),
            ("古典健体", "Classic Physique"),
            ("男子健体", "Men's Physique"),
            ("女子健美", "Women's Bodybuilding"),
            ("女子体格", "Women's Physique"),
            ("女子健身", "Fitness"),
            ("轮椅健美", "Wheelchair"),
            ("健康身材", "Wellness"),
            ("比基尼", "Bikini"),
            ("形体", "Figure"),
            ("、", ", "),
        ]
        for (zh, en) in pairs {
            s = s.replacingOccurrences(of: zh, with: en)
        }
        return s
    }
}
