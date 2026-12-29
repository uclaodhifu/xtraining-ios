import SwiftUI

// MARK: - 可以点「+」的一种食物（食物库网格、搜索结果、「点一下就记」共用）

struct DietPickVariant: Identifiable, Equatable {
    let label: String
    let food: BuiltinFood
    var id: String { food.id }
    var foodKey: String { DietFoodKey.make(foodId: nil, name: food.displayName) }
}

struct DietPickItem: Identifiable, Equatable {
    /// foodKey，和历史记录、餐盘里的一致
    let id: String
    let foodId: UUID?
    let name: String
    let shortName: String
    let alias: String?
    let per100: Nutrition
    let unitName: String?
    let unitGrams: Double?
    /// 第一次点「+」加多少：上次份量，没有就 1 个单位
    let startGrams: Double
    let photoFile: String?
    let source: String
    var builtinId: String? = nil
    var variants: [DietPickVariant] = []
    /// 搜索结果里每种做法各占一行，只认自己
    var exactOnly = false

    /// 同一种食物的所有做法都算它（记了煎蛋，鸡蛋那格也要显示个数）
    var keys: Set<String> { exactOnly ? [id] : Set([id] + variants.map(\.foodKey)) }

    var startText: String {
        DietCount.portionText(grams: startGrams, unit: unitName, unitGrams: unitGrams)
    }

    var startKcal: Int { Int(per100.scaled(grams: startGrams).kcal.rounded()) }

    func matches(_ entry: MealEntry) -> Bool {
        !entry.isFromSupplement && keys.contains(DietFoodKey.make(foodId: entry.foodId, name: entry.name))
    }
}

enum DietFoodName {
    /// 去掉括号里的做法：「鸡蛋（煮）」→「鸡蛋」
    static func stripped(_ name: String) -> String {
        let s = name.replacingOccurrences(of: "（[^）]*）|\\([^)]*\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? name : s
    }

    static func short(_ food: BuiltinFood) -> String {
        guard let common = DietCommonFoods.byFoodId[food.id] else { return stripped(food.displayName) }
        if common.id == food.id { return common.title }
        guard let v = common.variants.first(where: { $0.foodId == food.id }) else { return common.title }
        return AppLang.isChinese ? "\(common.title)（\(v.label)）" : "\(common.title) (\(v.label))"
    }
}

// MARK: - 从食物库 / 历史 / 我的食物生成

@MainActor
struct DietPickBuilder {
    let store: Store
    let db: FoodDatabase

    static var commonSource: String { AppLang.isChinese ? "常见食物" : "Common food" }

    func variants(of foodId: String) -> [DietPickVariant] {
        guard let common = DietCommonFoods.byFoodId[foodId] else { return [] }
        let list: [DietPickVariant] = common.variants.compactMap { v in
            db.byId[v.foodId].map { DietPickVariant(label: v.label, food: $0) }
        }
        return list.count > 1 ? list : []
    }

    func builtin(named name: String) -> BuiltinFood? {
        db.byName[DietFoodKey.normalizedName(name)]
    }

    func shortName(_ name: String) -> String {
        builtin(named: name).map(DietFoodName.short) ?? DietFoodName.stripped(name)
    }

    func pick(builtin food: BuiltinFood) -> DietPickItem {
        let name = food.displayName
        let last = store.lastPortion(foodId: nil, name: name)
        let unit = DietCount.resolveUnit(label: last?.unitLabel, grams: last?.grams, unit: food.unit, unitGrams: food.unitGrams)
        return DietPickItem(
            id: DietFoodKey.make(foodId: nil, name: name),
            foodId: nil,
            name: name,
            shortName: DietFoodName.short(food),
            alias: food.alias?.joined(separator: " "),
            per100: food.nutrition,
            unitName: unit.unit,
            unitGrams: unit.grams,
            startGrams: last?.grams ?? unit.grams ?? 100,
            photoFile: store.foodPhotoFile(foodId: nil, name: name),
            source: Self.commonSource,
            builtinId: food.id,
            variants: variants(of: food.id)
        )
    }

    func pick(food: FoodItem) -> DietPickItem {
        let last = store.lastPortion(foodId: food.id, name: food.name)
        let unit = DietCount.resolveUnit(label: last?.unitLabel, grams: last?.grams, unit: food.unitName, unitGrams: food.unitGrams)
        return DietPickItem(
            id: DietFoodKey.make(foodId: food.id, name: food.name),
            foodId: food.id,
            name: food.name,
            shortName: food.name,
            alias: nil,
            per100: food.per,
            unitName: unit.unit,
            unitGrams: unit.grams,
            startGrams: last?.grams ?? unit.grams ?? 100,
            photoFile: food.photoFile,
            source: food.source
        )
    }

    func pick(history item: DietFrequentItem) -> DietPickItem {
        if let fid = item.foodId, let food = store.foods.first(where: { $0.id == fid }) {
            return pick(food: food)
        }
        if item.foodId == nil, let food = builtin(named: item.name), Self.sameFood(food.nutrition, item.lastPer100) {
            return pick(builtin: food)
        }
        let unit = DietCount.resolveUnit(label: item.unitLabel, grams: item.lastGrams, unit: nil, unitGrams: nil)
        return DietPickItem(
            id: item.id,
            foodId: item.foodId,
            name: item.name,
            shortName: DietFoodName.stripped(item.name),
            alias: nil,
            per100: item.lastPer100,
            unitName: unit.unit,
            unitGrams: unit.grams,
            startGrams: max(1, item.lastGrams),
            photoFile: store.foodPhotoFile(foodId: item.foodId, name: item.name),
            source: item.source == "supplement" ? Self.commonSource : item.source
        )
    }

    /// 名字一样但热量差很多的，是用户自己改过的，按记录里的算
    static func sameFood(_ a: Nutrition, _ b: Nutrition) -> Bool {
        abs(a.kcal - b.kcal) <= max(5, a.kcal * 0.1)
    }

    /// 常吃：这一餐常吃的，接最近吃过的，再用常见食物补满
    func usual(for meal: DietMeal, limit: Int = 30) -> [DietPickItem] {
        let history = (store.frequentDietFoods(for: meal) + store.recentDietFoods).filter {
            $0.source != "supplement" && !["快速记录", "Quick Entry"].contains($0.name)
        }
        var result: [DietPickItem] = []
        var seen = Set<String>()
        func add(_ item: DietPickItem) {
            guard result.count < limit, seen.isDisjoint(with: item.keys) else { return }
            seen.formUnion(item.keys)
            result.append(item)
        }
        history.forEach { add(pick(history: $0)) }
        for common in DietCommonFoods.all where result.count < limit {
            if let food = db.byId[common.id] { add(pick(builtin: food)) }
        }
        return result
    }

    // MARK: 份量页

    func subject(pick: DietPickItem, meal: DietMeal, mode: DietPortionSubject.Mode = .addToTray) -> DietPortionSubject {
        DietPortionSubject(
            mode: mode,
            foodKey: pick.id,
            foodId: pick.foodId,
            name: pick.name,
            alias: pick.alias,
            sourceLabel: pick.source,
            per100: pick.per100,
            unitName: pick.unitName,
            unitGrams: pick.unitGrams,
            lastGrams: store.lastPortion(foodId: pick.foodId, name: pick.name)?.grams,
            initialGrams: max(1, pick.startGrams),
            initialMeal: meal,
            initialTime: Date(),
            photoFile: pick.photoFile,
            rawSource: pick.source,
            builtinId: pick.builtinId,
            variants: pick.variants
        )
    }

    func subject(tray item: DietTrayItem) -> DietPortionSubject {
        let food = item.foodId == nil ? builtin(named: item.name) : nil
        return DietPortionSubject(
            mode: .editTrayItem(item.id),
            foodKey: item.foodKey,
            foodId: item.foodId,
            name: item.name,
            alias: item.alias,
            sourceLabel: item.source,
            per100: item.per100,
            unitName: item.unitName,
            unitGrams: item.unitGrams,
            lastGrams: store.lastPortion(foodId: item.foodId, name: item.name)?.grams,
            initialGrams: max(1, item.grams),
            initialMeal: item.meal,
            initialTime: item.loggedAt,
            photoFile: item.photoFile,
            rawSource: item.source,
            builtinId: food?.id,
            variants: food.map { variants(of: $0.id) } ?? []
        )
    }

    func subject(entry: MealEntry) -> DietPortionSubject {
        let mine = store.foods.first(where: { $0.id == entry.foodId })
            ?? store.foods.first(where: { DietFoodKey.normalizedName($0.name) == DietFoodKey.normalizedName(entry.name) })
        let own = entry.grams > 0 ? entry.total.normalizedPer100(fromGrams: entry.grams) : entry.total
        var food: BuiltinFood? = nil
        if mine == nil, !entry.isFromSupplement, let hit = builtin(named: entry.name), Self.sameFood(hit.nutrition, own) {
            food = hit
        }
        let unit = DietCount.resolveUnit(
            label: entry.unitLabel,
            grams: entry.grams,
            unit: mine?.unitName ?? food?.unit,
            unitGrams: mine?.unitGrams ?? food?.unitGrams
        )
        return DietPortionSubject(
            mode: .editMealEntry(entry.id),
            foodKey: DietFoodKey.make(foodId: entry.foodId, name: entry.name),
            foodId: entry.foodId,
            name: entry.name,
            alias: food?.alias?.joined(separator: " "),
            sourceLabel: entry.isFromSupplement ? (AppLang.isChinese ? "补剂柜" : "Supplements") : entry.source,
            per100: mine?.per ?? food?.nutrition ?? own,
            unitName: unit.unit,
            unitGrams: unit.grams,
            lastGrams: store.lastPortion(foodId: entry.foodId, name: entry.name)?.grams,
            initialGrams: max(1, entry.grams),
            initialMeal: entry.meal,
            initialTime: entry.createdAt,
            photoFile: mine?.photoFile,
            rawSource: entry.source,
            builtinId: food?.id,
            variants: food.map { variants(of: $0.id) } ?? []
        )
    }
}

// MARK: - 餐盘

extension DietTrayItem {
    init(pick: DietPickItem, meal: DietMeal) {
        self.init(
            foodKey: pick.id,
            foodId: pick.foodId,
            name: pick.name,
            alias: pick.alias,
            per100: pick.per100,
            grams: pick.startGrams,
            unitName: pick.unitName,
            unitGrams: pick.unitGrams,
            unitLabel: DietCount.unitLabel(grams: pick.startGrams, unit: pick.unitName, unitGrams: pick.unitGrams),
            photoFile: pick.photoFile,
            source: pick.source,
            meal: meal
        )
    }

    /// 加减一步；减没了返回 nil
    func stepped(up: Bool) -> DietTrayItem? {
        let g = DietCount.next(grams: grams, unitGrams: unitGrams, up: up)
        guard g > 0 else { return nil }
        return DietTrayItem(
            id: id,
            foodKey: foodKey,
            foodId: foodId,
            name: name,
            alias: alias,
            per100: per100,
            grams: g,
            unitName: unitName,
            unitGrams: unitGrams,
            unitLabel: DietCount.unitLabel(grams: g, unit: unitName, unitGrams: unitGrams),
            photoFile: photoFile,
            source: source,
            meal: meal,
            loggedAt: loggedAt
        )
    }

    /// 加减按钮中间的字：「2」或「180 g」
    var amountText: String {
        if unitName != nil, let n = DietCount.count(grams: grams, unitGrams: unitGrams) { return DietCount.text(n) }
        return "\(Int(grams.rounded())) g"
    }
}

@MainActor
final class DietTrayModel: ObservableObject {
    @Published var items: [DietTrayItem]
    @Published var meal: DietMeal

    init(items: [DietTrayItem] = [], meal: DietMeal = DietMeal.currentMeal()) {
        self.items = items
        self.meal = meal
    }

    var totals: Nutrition { items.reduce(.zero) { $0 + $1.total } }

    func item(for pick: DietPickItem) -> DietTrayItem? {
        let keys = pick.keys
        return items.first { keys.contains($0.foodKey) }
    }

    func bump(_ pick: DietPickItem, up: Bool) {
        guard let current = item(for: pick), let idx = items.firstIndex(where: { $0.id == current.id }) else {
            if up { items.append(DietTrayItem(pick: pick, meal: meal)) }
            return
        }
        if let next = current.stepped(up: up) {
            items[idx] = next
        } else {
            items.remove(at: idx)
        }
    }

    func upsert(_ item: DietTrayItem) {
        meal = item.meal
        if let idx = items.firstIndex(where: { $0.id == item.id }) ?? items.firstIndex(where: { $0.foodKey == item.foodKey }) {
            items[idx] = item
        } else {
            items.append(item)
        }
    }

    /// 全部记到这一天这一餐，清空餐盘，返回餐次
    @discardableResult
    func commit(to store: Store, day: String) -> DietMeal {
        for item in items {
            var entry = item.toMealEntry(day: day)
            entry.meal = meal
            store.addMealEntry(entry)
        }
        items.removeAll()
        return meal
    }
}

// MARK: - 点一下就记

struct DietQuickLog: Equatable {
    let entry: MealEntry
    /// 加量之前的那条；nil 表示是新记的
    let previous: MealEntry?
}

extension Store {
    /// 点一下记一份；同一天同一餐已经有了，就在那一条上加一步
    @discardableResult
    func quickLog(_ pick: DietPickItem, day: String, meal: DietMeal, now: Date = Date()) -> DietQuickLog {
        if let old = mealEntries(on: day).last(where: { $0.meal == meal && pick.matches($0) }) {
            let key = DietFoodKey.make(foodId: old.foodId, name: old.name)
            let variant = key == pick.id ? nil : pick.variants.first(where: { $0.foodKey == key })?.food
            let unit = DietCount.resolveUnit(
                label: old.unitLabel,
                grams: old.grams,
                unit: variant?.unit ?? pick.unitName,
                unitGrams: variant?.unitGrams ?? pick.unitGrams
            )
            let grams = DietCount.next(grams: old.grams, unitGrams: unit.grams, up: true)
            setMealEntryPortion(
                id: old.id,
                grams: grams,
                per100: variant?.nutrition ?? pick.per100,
                unitLabel: DietCount.unitLabel(grams: grams, unit: unit.unit, unitGrams: unit.grams)
            )
            return DietQuickLog(entry: mealLog.first(where: { $0.id == old.id }) ?? old, previous: old)
        }
        var item = DietTrayItem(pick: pick, meal: meal).toMealEntry(day: day)
        item.createdAt = now
        addMealEntry(item)
        return DietQuickLog(entry: item, previous: nil)
    }

    func undoQuickLog(_ log: DietQuickLog) {
        if let previous = log.previous {
            replaceMealEntry(previous)
        } else {
            deleteMealEntry(id: log.entry.id)
        }
    }

    /// 按食物原始的每 100 g 重算，连点几次也不会有四舍五入误差
    func setMealEntryPortion(id: UUID, grams: Double, per100: Nutrition, unitLabel: String?) {
        guard let i = mealLog.firstIndex(where: { $0.id == id }) else { return }
        var entry = mealLog[i]
        entry.grams = max(1, grams)
        entry.total = per100.scaled(grams: entry.grams)
        entry.unitLabel = unitLabel
        mealLog[i] = entry
    }

    /// 按 id 整条替换
    func replaceMealEntry(_ entry: MealEntry) {
        guard let i = mealLog.firstIndex(where: { $0.id == entry.id }) else { return }
        mealLog[i] = entry
    }
}

extension MealEntry {
    /// 份量页保存后的样子：换了做法就换名称和营养，id 和日期不变
    func applying(_ item: DietTrayItem) -> MealEntry {
        var entry = self
        entry.meal = item.meal
        entry.createdAt = item.loggedAt
        // 食物和克数都没动，总量和标签照旧，不重新四舍五入
        if item.name == name, abs(item.grams - grams) < 0.5 {
            entry.unitLabel = item.unitLabel ?? unitLabel
            return entry
        }
        entry.name = item.name
        entry.foodId = item.foodId
        entry.grams = item.grams
        entry.total = item.total
        entry.unitLabel = item.unitLabel
        return entry
    }
}
