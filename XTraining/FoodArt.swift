import SwiftUI

// MARK: - 食物插画（原创，透明底，放进 Assets.xcassets/FoodArt）：先认具体食物，认不出再按 22 个分类

enum FoodArtCategory: String, CaseIterable, Hashable {
    case rice
    case noodle
    case bread
    case oats
    case chicken
    case beef
    case pork
    case seafood
    case egg
    case soy
    case dairy
    case cheese
    case leafy
    case cruciferous
    case veggie
    case fruit
    case nuts
    case drink
    case snack
    case protein
    case capsule
    case plate
}

enum FoodArt {
    /// 图片名：具体食物只在自己的分类里细分，不跨分类找
    static func assetName(for name: String, alias: String? = nil) -> String {
        let s = name.lowercased()
        func has(_ keywords: String...) -> Bool { keywords.contains { s.contains($0) } }
        let art: String
        // 先只看名字，认不出再看别名：「黄瓜」的别名里有「水果黄瓜」，一起看会画成苹果
        let byName = category(for: name)
        switch byName == .plate ? category(for: name, alias: alias) : byName {
        case .rice:
            if has("玉米", "corn") { art = "corn" }
            else if has("红薯", "地瓜", "紫薯", "sweet potato") { art = "sweetpotato" }
            else { art = "rice" }
        case .noodle: art = "noodle"
        case .bread: art = has("馒头", "包子", "花卷", "小笼", "steamed") ? "mantou" : "toast"
        case .oats: art = "oats"
        case .chicken: art = "chicken"
        case .beef: art = "steak"
        case .pork: art = "pork"
        case .seafood: art = has("虾", "shrimp", "prawn") ? "shrimp" : "salmon"
        case .egg: art = "egg"
        case .soy: art = has("豆浆", "soy milk") ? "milk" : "tofu"
        case .dairy: art = has("酸奶", "发酵乳", "yogurt", "yoghurt", "skyr") ? "yogurt" : "milk"
        case .cheese: art = "cheese"
        case .leafy: art = "leafy"
        case .cruciferous: art = "broccoli"
        case .veggie: art = has("黄瓜", "青瓜", "cucumber") ? "cucumber" : "tomato"
        case .fruit:
            if has("香蕉", "banana") { art = "banana" }
            else if has("牛油果", "鳄梨", "avocado") { art = "avocado" }
            else { art = "apple" }
        case .nuts: art = "almond"
        case .drink: art = "coffee"
        case .snack: art = "snack"
        case .protein: art = "protein"
        case .capsule: art = "capsule"
        case .plate: art = "plate"
        }
        return "foodart_\(art)"
    }

    /// 按食物名称与别名顺序匹配类别，匹配不到返回通用「餐盘」兜底
    static func category(for name: String, alias: String? = nil) -> FoodArtCategory {
        let raw = [name, alias ?? ""]
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return .plate }
        let lower = raw.lowercased()

        func matches(_ keywords: [String]) -> Bool {
            keywords.contains { kw in
                raw.contains(kw) || lower.contains(kw)
            }
        }

        // 0. 名字里带了别的食物的字，先认出来（牛油果不是牛肉，杏鲍菇不是水果）
        if matches(["蛋白棒", "蛋黄酥", "牛奶巧克力", "红薯干", "山楂卷", "protein bar"]) { return .snack }
        if matches(["牛角包", "菠萝包", "croissant"]) { return .bread }
        if matches(["杏鲍菇", "海鲜菇", "鸡枞菌", "牛肝菌", "樱桃萝卜", "水果萝卜", "豆芽"]) { return .veggie }
        if matches(["红牛", "电解质", "葡萄酒", "柠檬茶", "奶茶", "果茶"]) { return .drink }
        if raw.hasPrefix("牛油果") || raw.hasPrefix("桂圆") || lower.hasPrefix("avocado") { return .fruit }

        // 1. 补剂 / 蛋白粉（优先，避免「蛋白粉」落入蛋或奶）
        if matches([
            "蛋白粉", "乳清", "酪蛋白", "增肌粉", "分离蛋白", "水解蛋白", "植物蛋白",
            "whey", "casein", "protein powder", "protein shake", "mass gainer", "isolate"
        ]) {
            return .protein
        }
        if matches([
            "鱼油", "深海鱼油", "omega", "维生素", "维他命", "胶囊", "软胶囊", "钙片", "肌酸", "镁", "锌", "补剂", "叶酸", "辅酶", "益生菌",
            "fish oil", "vitamin", "capsule", "softgel", "creatine", "magnesium", "zinc", "supplement", "coq10", "probiotic"
        ]) {
            return .capsule
        }

        // 2. 蛋类（须在鸡肉前，避免「鸡蛋」误判为鸡肉）
        if matches([
            "鸡蛋", "鸭蛋", "鹅蛋", "鹌鹑蛋", "水煮蛋", "煮蛋", "煎蛋", "荷包蛋", "炒蛋", "茶叶蛋", "卤蛋", "蒸蛋", "蛋清", "蛋白", "蛋黄", "蛋羹", "玉子",
            "egg", "omelet", "omelette", "frittata"
        ]) {
            return .egg
        }

        // 3. 奶酪（须在奶与酸奶前）
        if matches([
            "奶酪", "芝士", "起司", "干酪", "马苏里拉", "切达", "帕玛森", "奶油奶酪", "再制干酪",
            "cheese", "cheddar", "mozzarella", "parmesan", "ricotta", "cottage"
        ]) {
            return .cheese
        }

        // 4. 奶与酸奶
        if matches([
            "酸奶", "希腊酸奶", "牛奶", "纯奶", "鲜奶", "脱脂奶", "低脂奶", "全脂奶", "羊奶", "舒化奶", "发酵乳", "乳酸菌", "养乐多", "奶昔",
            "yogurt", "yoghurt", "milk", "skyr", "kefir", "dairy"
        ]) {
            return .dairy
        }

        // 5. 豆制品
        if matches([
            "豆腐", "嫩豆腐", "老豆腐", "北豆腐", "南豆腐", "内酯豆腐", "豆浆", "豆干", "豆腐干", "豆皮", "千张", "腐竹", "毛豆", "纳豆", "黄豆", "黑豆", "青豆", "鹰嘴豆", "扁豆", "红豆", "绿豆", "素鸡",
            "tofu", "soy", "edamame", "tempeh", "chickpea", "lentil", "bean"
        ]) {
            return .soy
        }

        // 6. 鱼虾海鲜
        if matches([
            "三文鱼", "金枪鱼", "鳕鱼", "巴沙鱼", "龙利鱼", "鲈鱼", "带鱼", "草鱼", "鲫鱼", "黄鱼", "秋刀鱼", "青花鱼", "鲭鱼", "鲷鱼", "鳗鱼", "鱼排", "鱼片", "鱼肉", "鱼",
            "虾", "大虾", "虾仁", "基围虾", "明虾", "小龙虾", "蟹", "螃蟹", "蛤", "花蛤", "扇贝", "生蚝", "牡蛎", "蛏子", "鱿鱼", "章鱼", "墨鱼", "海参", "海鲜", "鲍鱼",
            "salmon", "tuna", "cod", "tilapia", "mackerel", "trout", "sardine", "fish", "shrimp", "prawn", "crab", "lobster", "oyster", "squid", "seafood"
        ]) {
            return .seafood
        }

        // 7. 牛肉
        if matches([
            "牛排", "牛肉", "牛腱", "牛腩", "肥牛", "牛柳", "西冷", "菲力", "眼肉", "牛里脊", "牛百叶", "牛肚", "牛肉丸", "牛肉干", "卤牛肉", "牛",
            "beef", "steak", "sirloin", "ribeye", "brisket", "veal"
        ]) {
            return .beef
        }

        // 8. 猪肉 / 加工肉 / 羊肉
        if matches([
            "猪肉", "瘦肉", "猪里脊", "里脊", "排骨", "五花肉", "梅花肉", "猪蹄", "培根", "火腿", "午餐肉", "香肠", "烤肠", "热狗", "腊肉", "肉松", "肉丸", "羊肉", "羊排", "羊腿", "肥羊",
            "pork", "bacon", "ham", "sausage", "hot dog", "lamb", "mutton"
        ]) {
            return .pork
        }

        // 9. 鸡肉 / 禽肉
        if matches([
            "鸡胸", "鸡腿", "鸡翅", "鸡肉", "白斩鸡", "口水鸡", "烧鸡", "烤鸡", "炸鸡", "鸡丁", "鸡块", "鸡排", "鸡丸", "火鸡", "鸭肉", "鸭胸", "烤鸭", "鸭腿", "鹅肉", "鸡",
            "chicken", "turkey", "duck", "poultry", "breast"
        ]) {
            return .chicken
        }

        // 10. 西兰花等十字花科
        if matches([
            "西兰花", "花椰菜", "菜花", "白花菜", "卷心菜", "包菜", "圆白菜", "甘蓝", "紫甘蓝", "羽衣甘蓝", "孢子甘蓝", "抱子甘蓝", "大白菜", "小白菜", "娃娃菜", "芥蓝", "儿菜",
            "broccoli", "cauliflower", "cabbage", "kale", "brussels", "bok choy"
        ]) {
            return .cruciferous
        }

        // 11. 绿叶菜
        if matches([
            "菠菜", "生菜", "油麦菜", "空心菜", "通心菜", "芹菜", "西芹", "韭菜", "茼蒿", "苋菜", "菜心", "上海青", "青菜", "油菜", "鸡毛菜", "木耳菜", "豌豆苗", "芝麻菜", "沙拉", "蔬菜沙拉",
            "spinach", "lettuce", "arugula", "celery", "salad", "greens", "chard"
        ]) {
            return .leafy
        }

        // 12. 粥与燕麦
        if matches([
            "燕麦", "麦片", "即食燕麦", "隔夜燕麦", "燕麦粥", "白粥", "小米粥", "皮蛋瘦肉粥", "八宝粥", "南瓜粥", "紫薯粥", "糙米粥", "杂粮粥", "稀饭", "粥", "麦糊",
            "oat", "oatmeal", "porridge", "congee", "granola", "muesli", "cereal"
        ]) {
            return .oats
        }

        // 13. 面食与饺子
        if matches([
            "面条", "拉面", "挂面", "手擀面", "阳春面", "拌面", "炒面", "汤面", "焖面", "冷面", "热干面", "担担面", "刀削面", "意面", "意大利面", "通心粉", "乌冬", "荞麦面", "方便面", "泡面",
            "米线", "米粉", "河粉", "肠粉", "粉丝", "粉条", "凉皮", "螺蛳粉", "酸辣粉", "年糕", "饺子", "水饺", "煎饺", "蒸饺", "馄饨", "云吞", "抄手",
            "noodle", "pasta", "spaghetti", "ramen", "udon", "soba", "macaroni", "dumpling", "wonton", "vermicelli"
        ]) {
            return .noodle
        }

        // 14. 零食饼干（须在面包前，避免「全麦苏打饼干」因含「全麦」落入面包）
        if matches([
            "饼干", "苏打饼", "曲奇", "威化", "蛋卷", "蛋糕", "芝士蛋糕", "慕斯", "布朗尼", "马卡龙", "泡芙", "甜甜圈", "巧克力", "黑巧", "蛋白棒", "能量棒", "谷物棒", "薯片", "锅巴", "米饼", "爆米花", "糖果", "软糖", "冰淇淋", "雪糕", "布丁", "果冻", "月饼", "粽子", "甜点", "点心", "零食", "辣条",
            "cracker", "cookie", "biscuit", "cake", "brownie", "chocolate", "protein bar", "energy bar", "granola bar", "chip", "crisp", "popcorn", "candy", "ice cream", "donut", "doughnut", "snack", "dessert", "wafer"
        ]) {
            return .snack
        }

        // 15. 面包与中式面点
        if matches([
            "面包", "吐司", "全麦吐司", "全麦面包", "欧包", "贝果", "可颂", "牛角包", "法棍", "列巴", "馒头", "花卷", "包子", "小笼包", "生煎", "烧麦", "烧饼", "手抓饼", "煎饼", "卷饼", "肉夹馍", "三明治", "汉堡", "披萨", "华夫饼", "松饼", "司康", "馕", "全麦",
            "bread", "toast", "bagel", "croissant", "baguette", "bun", "sandwich", "burger", "pizza", "waffle", "pancake", "tortilla", "wrap", "muffin", "scone"
        ]) {
            return .bread
        }

        // 16. 米饭与主食薯类
        if matches([
            "米饭", "白米饭", "白饭", "糙米", "黑米", "紫米", "红米", "糯米", "杂粮饭", "藜麦", "饭团", "寿司", "炒饭", "盖饭", "拌饭", "煲仔饭", "焖饭", "大米", "小米",
            "玉米", "甜玉米", "糯玉米", "红薯", "地瓜", "紫薯", "土豆", "马铃薯", "土豆泥", "山药", "芋头", "紫芋", "板栗", "南瓜饭", "饭",
            "rice", "quinoa", "sushi", "onigiri", "potato", "sweet potato", "corn", "yam", "taro", "couscous"
        ]) {
            return .rice
        }

        // 17. 坚果种子
        if matches([
            "坚果", "杏仁", "巴旦木", "核桃", "碧根果", "腰果", "开心果", "夏威夷果", "榛子", "松子", "花生", "花生酱", "杏仁酱", "芝麻", "芝麻酱", "瓜子", "南瓜子", "葵花籽", "奇亚籽", "亚麻籽", "每日坚果",
            "almond", "walnut", "cashew", "peanut", "pistachio", "pecan", "macadamia", "hazelnut", "nut", "seed", "chia", "flax", "sesame"
        ]) {
            return .nuts
        }

        // 18. 水果
        if matches([
            "苹果", "香蕉", "橙子", "脐橙", "橘子", "柑橘", "沃柑", "砂糖橘", "柚子", "西柚", "葡萄柚", "柠檬", "青柠", "梨", "香梨", "雪梨", "桃子", "水蜜桃", "油桃", "黄桃", "李子", "杏", "葡萄", "提子", "阳光玫瑰", "草莓", "蓝莓", "树莓", "黑莓", "蔓越莓", "桑葚", "樱桃", "车厘子", "西瓜", "哈密瓜", "甜瓜", "香瓜", "芒果", "菠萝", "凤梨", "猕猴桃", "奇异果", "火龙果", "牛油果", "鳄梨", "石榴", "柿子", "山楂", "木瓜", "百香果", "榴莲", "山竹", "荔枝", "龙眼", "桂圆", "椰肉", "无花果", "红枣", "枣", "水果",
            "apple", "banana", "orange", "grapefruit", "lemon", "pear", "peach", "plum", "grape", "strawberry", "blueberry", "raspberry", "blackberry", "cherry", "watermelon", "melon", "mango", "pineapple", "kiwi", "avocado", "pomegranate", "papaya", "fig", "date", "fruit"
        ]) {
            return .fruit
        }

        // 19. 其他蔬菜
        if matches([
            "番茄", "西红柿", "圣女果", "黄瓜", "青瓜", "胡萝卜", "白萝卜", "萝卜", "茄子", "青椒", "彩椒", "甜椒", "辣椒", "洋葱", "大葱", "蒜苗", "蒜苔", "蘑菇", "香菇", "金针菇", "平菇", "杏鲍菇", "口蘑", "茶树菇", "松茸", "菌菇", "木耳", "银耳", "冬瓜", "南瓜", "贝贝南瓜", "丝瓜", "苦瓜", "西葫芦", "佛手瓜", "芦笋", "秋葵", "四季豆", "豆角", "荷兰豆", "甜豆", "豌豆", "蚕豆", "莲藕", "藕", "竹笋", "春笋", "冬笋", "笋", "海带", "紫菜", "裙带菜", "魔芋", "蔬菜",
            "tomato", "cucumber", "carrot", "radish", "eggplant", "aubergine", "pepper", "onion", "garlic", "mushroom", "pumpkin", "squash", "zucchini", "asparagus", "okra", "green bean", "pea", "lotus", "bamboo", "seaweed", "kelp", "veggie", "vegetable"
        ]) {
            return .veggie
        }

        // 20. 饮料
        if matches([
            "咖啡", "美式", "拿铁", "卡布奇诺", "摩卡", "澳白", "生椰拿铁", "茶", "绿茶", "红茶", "乌龙茶", "奶茶", "果茶", "柠檬茶", "可乐", "雪碧", "芬达", "汽水", "苏打水", "气泡水", "果汁", "橙汁", "苹果汁", "椰子水", "椰汁", "豆奶", "燕麦奶", "杏仁奶", "运动饮料", "脉动", "佳得乐", "电解质", "红牛", "魔爪", "啤酒", "红酒", "白酒", "清酒", "鸡尾酒", "饮品", "饮料", "汤",
            "coffee", "latte", "americano", "espresso", "cappuccino", "mocha", "tea", "matcha", "cola", "coke", "soda", "juice", "coconut water", "smoothie", "drink", "beverage", "electrolyte", "beer", "wine", "soup"
        ]) {
            return .drink
        }

        return .plate
    }
}

// MARK: - 食物小图统一组件（优先本地照片异步加载，无照片显示统一扁平插画）

struct FoodThumb: View, Equatable {
    let name: String
    var alias: String? = nil
    var photoFile: String? = nil
    var size: CGFloat = 44
    var cornerRadius: CGFloat? = nil
    /// false：只画食物，不要灰底（放在白卡片里用）；自己拍的照片不受影响
    var showsTile: Bool = true

    @Environment(\.colorScheme) private var scheme

    static func == (lhs: FoodThumb, rhs: FoodThumb) -> Bool {
        lhs.name == rhs.name
            && lhs.alias == rhs.alias
            && lhs.photoFile == rhs.photoFile
            && lhs.size == rhs.size
            && lhs.cornerRadius == rhs.cornerRadius
            && lhs.showsTile == rhs.showsTile
    }

    private var resolvedRadius: CGFloat {
        cornerRadius ?? (size * 0.3)
    }

    private var hasPhoto: Bool { !(photoFile ?? "").isEmpty }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)
        Group {
            if let file = photoFile, !file.isEmpty {
                AsyncThumb(file: file, pointSize: size, cornerRadius: resolvedRadius) {
                    artView
                }
            } else {
                artView
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay {
            if scheme == .light && (showsTile || hasPhoto) {
                shape.strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5)
            }
        }
    }

    private var artView: some View {
        ZStack {
            if showsTile { DietPalette.artTile(scheme) }
            Image(FoodArt.assetName(for: name, alias: alias))
                .resizable()
                .scaledToFit()
                .padding(showsTile ? size * 0.08 : 0)
        }
        .frame(width: size, height: size)
    }
}
