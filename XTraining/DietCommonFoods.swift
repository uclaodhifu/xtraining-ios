import Foundation

// MARK: - 最常用的食物（只存 id，营养和单位都从食物库里取，不写死热量）

struct DietCommonFood: Identifiable, Equatable {
    struct Variant: Equatable {
        let foodId: String
        let zh: String
        let en: String
        var label: String { AppLang.isChinese ? zh : en }
    }

    /// 默认做法的食物 id
    let id: String
    /// 网格上的短名；记到饮食里的仍是食物库的全名，历史和「上次份量」才不会断
    let zh: String
    let en: String
    var variants: [Variant] = []

    var title: String { AppLang.isChinese ? zh : en }
    var foodIds: [String] { variants.isEmpty ? [id] : variants.map(\.foodId) }
}

enum DietCommonFoods {
    static let all: [DietCommonFood] = [
        DietCommonFood(id: "cn-0135", zh: "鸡蛋", en: "Egg", variants: [
            .init(foodId: "cn-0135", zh: "水煮", en: "Boiled"),
            .init(foodId: "cn-0136", zh: "煎", en: "Fried"),
            .init(foodId: "cn-0139", zh: "茶叶蛋", en: "Tea"),
        ]),
        DietCommonFood(id: "cn-0096", zh: "鸡胸肉", en: "Chicken breast", variants: [
            .init(foodId: "cn-0095", zh: "生重", en: "Raw"),
            .init(foodId: "cn-0096", zh: "水煮", en: "Boiled"),
            .init(foodId: "cn-0097", zh: "香煎", en: "Seared"),
            .init(foodId: "cn-0545", zh: "奥尔良", en: "Orleans"),
        ]),
        DietCommonFood(id: "cn-0001", zh: "米饭", en: "Rice", variants: [
            .init(foodId: "cn-0001", zh: "白米", en: "White"),
            .init(foodId: "cn-0002", zh: "糙米", en: "Brown"),
            .init(foodId: "cn-0004", zh: "黑米", en: "Black"),
        ]),
        DietCommonFood(id: "cn-0112", zh: "牛排", en: "Steak", variants: [
            .init(foodId: "cn-0112", zh: "西冷", en: "Sirloin"),
            .init(foodId: "cn-0113", zh: "眼肉", en: "Ribeye"),
            .init(foodId: "cn-0111", zh: "里脊", en: "Tenderloin"),
        ]),
        DietCommonFood(id: "cn-0179", zh: "虾仁", en: "Shrimp"),
        DietCommonFood(id: "cn-0163", zh: "三文鱼", en: "Salmon", variants: [
            .init(foodId: "cn-0162", zh: "刺身", en: "Raw"),
            .init(foodId: "cn-0163", zh: "香煎", en: "Seared"),
            .init(foodId: "cn-0842", zh: "烟熏", en: "Smoked"),
        ]),
        DietCommonFood(id: "cn-0074", zh: "红薯", en: "Sweet potato"),
        DietCommonFood(id: "cn-0151", zh: "希腊酸奶", en: "Greek yogurt", variants: [
            .init(foodId: "cn-0151", zh: "低脂", en: "Low-fat"),
            .init(foodId: "cn-0152", zh: "0 脂", en: "Nonfat"),
        ]),
        DietCommonFood(id: "cn-0192", zh: "豆腐", en: "Tofu", variants: [
            .init(foodId: "cn-0192", zh: "老豆腐", en: "Firm"),
            .init(foodId: "cn-0193", zh: "嫩豆腐", en: "Soft"),
            .init(foodId: "cn-0194", zh: "内酯", en: "Silken"),
        ]),
        DietCommonFood(id: "cn-0099", zh: "鸡腿肉", en: "Chicken thigh", variants: [
            .init(foodId: "cn-0098", zh: "去皮生", en: "Raw"),
            .init(foodId: "cn-0099", zh: "去皮熟", en: "Skinless"),
            .init(foodId: "cn-0100", zh: "带皮熟", en: "Skin on"),
        ]),
        DietCommonFood(id: "cn-0110", zh: "牛腱子", en: "Beef shank"),
        DietCommonFood(id: "cn-0165", zh: "鳕鱼", en: "Cod"),
        DietCommonFood(id: "cn-0019", zh: "燕麦粥", en: "Oatmeal"),
        DietCommonFood(id: "cn-0069", zh: "全麦吐司", en: "Wheat toast"),
        DietCommonFood(id: "cn-0038", zh: "馒头", en: "Steamed bun"),
        DietCommonFood(id: "cn-0023", zh: "面条", en: "Noodles", variants: [
            .init(foodId: "cn-0023", zh: "白面", en: "Wheat"),
            .init(foodId: "cn-0021", zh: "荞麦", en: "Soba"),
            .init(foodId: "cn-0025", zh: "全麦", en: "Whole"),
            .init(foodId: "cn-0027", zh: "意面", en: "Pasta"),
        ]),
        DietCommonFood(id: "cn-0079", zh: "玉米", en: "Corn", variants: [
            .init(foodId: "cn-0079", zh: "甜玉米", en: "Sweet"),
            .init(foodId: "cn-0080", zh: "糯玉米", en: "Waxy"),
        ]),
        DietCommonFood(id: "cn-0075", zh: "紫薯", en: "Purple potato"),
        DietCommonFood(id: "cn-0076", zh: "土豆", en: "Potato"),
        DietCommonFood(id: "cn-0145", zh: "牛奶", en: "Milk", variants: [
            .init(foodId: "cn-0145", zh: "全脂", en: "Whole"),
            .init(foodId: "cn-0146", zh: "低脂", en: "Low-fat"),
            .init(foodId: "cn-0147", zh: "脱脂", en: "Skim"),
        ]),
        DietCommonFood(id: "cn-0205", zh: "无糖豆浆", en: "Soy milk"),
        DietCommonFood(id: "cn-0210", zh: "西兰花", en: "Broccoli"),
        DietCommonFood(id: "cn-0230", zh: "西红柿", en: "Tomato"),
        DietCommonFood(id: "cn-0229", zh: "黄瓜", en: "Cucumber"),
        DietCommonFood(id: "cn-0214", zh: "生菜", en: "Lettuce"),
        DietCommonFood(id: "cn-0212", zh: "菠菜", en: "Spinach"),
        DietCommonFood(id: "cn-0236", zh: "胡萝卜", en: "Carrot"),
        DietCommonFood(id: "cn-0267", zh: "香蕉", en: "Banana"),
        DietCommonFood(id: "cn-0266", zh: "苹果", en: "Apple"),
        DietCommonFood(id: "cn-0268", zh: "橙子", en: "Orange"),
        DietCommonFood(id: "cn-0275", zh: "蓝莓", en: "Blueberries"),
        DietCommonFood(id: "cn-0293", zh: "牛油果", en: "Avocado"),
        DietCommonFood(id: "cn-0309", zh: "巴旦木", en: "Almonds"),
        DietCommonFood(id: "cn-0158", zh: "蛋白粉", en: "Whey protein", variants: [
            .init(foodId: "cn-0158", zh: "浓缩", en: "Concentrate"),
            .init(foodId: "cn-0159", zh: "分离", en: "Isolate"),
        ]),
        DietCommonFood(id: "cn-0416", zh: "美式咖啡", en: "Americano"),
    ]

    static let byFoodId: [String: DietCommonFood] = {
        var map: [String: DietCommonFood] = [:]
        for food in all {
            for id in food.foodIds { map[id] = food }
        }
        return map
    }()

    /// 分小 / 中 / 大的食物
    static let sized: Set<String> = ["cn-0135", "cn-0136", "cn-0139"]
}

// MARK: - 食物库网格的分类

enum DietFoodGroup: String, CaseIterable, Hashable {
    case meatEgg, staple, veggie, fruit, dairySoy, other

    var title: String {
        switch self {
        case .meatEgg: return AppLang.isChinese ? "肉蛋" : "Meat & Eggs"
        case .staple: return AppLang.isChinese ? "主食" : "Staples"
        case .veggie: return AppLang.isChinese ? "蔬菜" : "Veggies"
        case .fruit: return AppLang.isChinese ? "水果" : "Fruit"
        case .dairySoy: return AppLang.isChinese ? "奶豆" : "Dairy & Soy"
        case .other: return AppLang.isChinese ? "其他" : "Other"
        }
    }

    static func of(_ category: FoodArtCategory) -> DietFoodGroup {
        switch category {
        case .egg, .chicken, .beef, .pork, .seafood: return .meatEgg
        case .rice, .noodle, .bread, .oats: return .staple
        case .leafy, .cruciferous, .veggie: return .veggie
        case .fruit: return .fruit
        case .dairy, .cheese, .soy: return .dairySoy
        case .nuts, .drink, .snack, .protein, .capsule, .plate: return .other
        }
    }

    /// 常用的排前面，后面接国内库里带单位的；其余的靠搜索
    static func build(from items: [BuiltinFood]) -> [DietFoodGroup: [BuiltinFood]] {
        let byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var result: [DietFoodGroup: [BuiltinFood]] = [:]
        for common in DietCommonFoods.all {
            guard let food = byId[common.id] else { continue }
            result[of(FoodArt.category(for: food.name)), default: []].append(food)
        }
        for food in items where food.src == "cn" && (food.unitGrams ?? 0) > 0 && DietCommonFoods.byFoodId[food.id] == nil {
            result[of(FoodArt.category(for: food.name)), default: []].append(food)
        }
        return result
    }
}
