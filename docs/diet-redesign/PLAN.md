# 饮食页 + 食物库改版（实施计划 / 交接）

写给实施方（反重力）。每个 PR 由 Claude 按文末「验收清单」验收。对照的代码是 `main @ 664a560` 加上分支 `claude/diet-ring-tap`（圆环点击的改动）。开工前先读 `CLAUDE.md` 和 `specs/ui-rules.md`。

目标：打开就能看图挑食物，按「几个」记，常吃的点一下就记好。

## 现状（为什么要改）

- 云端食物库有 2,210 种食物，1,677 种带单位（个、块、碗…），但 App 只在搜索时显示，不搜就看不到。
- 份量页以克数为主，单位只有「1 个」一个按钮，记 3 个鸡蛋要拖到 150 g。
- 食物图只有 22 张分类图，牛油果和苹果长一样。

## 用户已经定下的（不要改）

1. 饮食页用**方案 A「一点就记」**（用户 12-28 选定），不做方案 B、C。
2. 圆环的点法以 `claude/diet-ring-tap` 为准，**不能丢**：点圆环切换「还能吃 / 已吃」，弧长和数字一致；点蛋白 / 碳水 / 脂肪看来源；点「已吃 / 目标」进目标页。
3. 首页的 X 大卡和饮食小卡不动。
4. 同一个手势到哪都一样（左滑删除）；能撤销就不弹窗问；点按目标至少 44pt。

## 效果图和素材（都在本目录）

| 文件 | 内容 |
|---|---|
| `2-today.jpg` | 饮食页方案 A |
| `1-library.jpg` | 食物库网格 / 鸡蛋份量页 / 鸡胸肉份量页 |
| `3-dark.jpg` | 方案 A 和食物库的夜间 |
| `food-art/*.png` | 31 张新食物图，512×512，透明底，原创，可直接打包 |

图里的字体和图标是替代品，用 SF 字体和 SF Symbols。数字是示例。图和文字不一致时以文字为准。

## 分 3 个 PR

| PR | 分支 | 内容 |
|---|---|---|
| 1 | `diet-count` | 新食物图、按个数的计算、份量页 |
| 2 | `diet-library` | 食物库网格，添加面板用同一套 |
| 3 | `diet-today` | 饮食页方案 A |

- `diet-count` 从最新 `main` 拉。开工时如果 `main` 里还没有 `DietRingState`，说明圆环改动还没合并，就从 `claude/diet-ring-tap` 拉。
- `diet-library` 从 `diet-count` 拉，`diet-today` 从 `diet-library` 拉，PR 目标是各自的上一个分支。前一个合并后把下一个的目标改成 `main`。
- 每个 PR 跑一次 `tests.yml`，再跑 `screenshots.yml`（`internal=true`，中文，白天 + 夜间），截图贴进 PR。GitHub 有时没有空闲的 Mac，任务会在 15 分钟后失败，重跑即可。
- **不要合并，不要发 TestFlight。**

文案：饮食模块现有写法是 `AppLang.isChinese ? "中文" : "English"`，照这个写，中英文都要有。如果用了 `String(localized:)`，就要进 `Localizable.xcstrings`。

---

## PR 1：食物图 + 按个数 + 份量页

### 1.1 食物图（`FoodArt.swift`、`Assets.xcassets/FoodArt`）

把 `food-art/*.png` 加成 imageset，名字用 `foodart_<文件名>`。新图是透明底，`FoodThumb.artView` 改成「底色 + 图」：

```swift
private var artView: some View {
    ZStack {
        DietPalette.artTile(scheme)            // 白天 #F3F2F5，夜间 #29292C，新加到 DietPalette
        Image(FoodArt.assetName(for: name, alias: alias))
            .resizable()
            .scaledToFit()
            .padding(size * 0.08)
    }
    .frame(width: size, height: size)
}
```

选图分两步：先按具体食物，再按原来的 22 个分类。**`FoodArt.category(for:)` 的判断顺序和现有测试不动。** 具体食物只在对应分类里找，避免「苹果醋」「牛油果油」这类误配以外的新误配：

```swift
static func assetName(for name: String, alias: String? = nil) -> String {
    let cat = category(for: name, alias: alias)
    let s = name.lowercased()
    func has(_ k: String...) -> Bool { k.contains { s.contains($0) } }
    let art: String
    switch cat {
    case .seafood: art = has("虾", "shrimp", "prawn") ? "shrimp" : "salmon"
    case .rice:    art = has("玉米", "corn") ? "corn"
                       : has("红薯", "地瓜", "紫薯", "sweet potato") ? "sweetpotato" : "rice"
    case .bread:   art = has("馒头", "包子", "花卷", "bun") ? "mantou" : "toast"
    case .dairy:   art = has("酸奶", "yogurt", "yoghurt", "skyr") ? "yogurt" : "milk"
    case .fruit:   art = has("香蕉", "banana") ? "banana" : has("牛油果", "鳄梨", "avocado") ? "avocado" : "apple"
    case .veggie:  art = has("黄瓜", "cucumber") ? "cucumber" : "tomato"
    case .noodle: art = "noodle";   case .oats: art = "oats"
    case .chicken: art = "chicken"; case .beef: art = "steak"
    case .pork: art = "pork";       case .egg: art = "egg"
    case .soy: art = "tofu";        case .cheese: art = "cheese"
    case .leafy: art = "leafy";     case .cruciferous: art = "broccoli"
    case .nuts: art = "almond";     case .drink: art = "coffee"
    case .snack: art = "snack";     case .protein: art = "protein"
    case .capsule: art = "capsule"; case .plate: art = "plate"
    }
    return "foodart_\(art)"
}
```

用户自己拍的照片仍然优先。旧的 `food_*` 图和 `FoodArtCategory.assetName` 没有别处引用后删掉（补剂页也用 `FoodThumb`，会一起换新图）。

### 1.2 常见食物表（新文件 `DietCommonFoods.swift`）

只存 id，营养和单位都从 `FoodDatabase.items` 里按 id 取，**不要在代码里写死热量**。库还没下载或某个 id 不存在时跳过那一项。

```swift
struct DietCommonFood: Identifiable, Equatable {
    struct Variant: Equatable { let foodId: String; let zh: String; let en: String }
    let id: String          // 默认做法的 foodId
    let zh: String          // 网格上的短名
    let en: String
    var variants: [Variant] = []   // 份量页「做法」，空就不显示
}
```

| 短名 | 默认 id | 做法（id） |
|---|---|---|
| 鸡蛋 | cn-0135 | 水煮 cn-0135、煎蛋 cn-0136、茶叶蛋 cn-0139 |
| 鸡胸肉 | cn-0096 | 生重 cn-0095、水煮 cn-0096、香煎 cn-0097、奥尔良 cn-0545 |
| 米饭 | cn-0001 | 白米 cn-0001、糙米 cn-0002、黑米 cn-0004 |
| 牛排 | cn-0112 | 西冷 cn-0112、眼肉 cn-0113、里脊 cn-0111 |
| 虾仁 | cn-0179 | |
| 三文鱼 | cn-0163 | 刺身 cn-0162、香煎 cn-0163、烟熏 cn-0842 |
| 红薯 | cn-0074 | |
| 希腊酸奶 | cn-0151 | 低脂 cn-0151、0 脂 cn-0152 |
| 豆腐 | cn-0192 | 老豆腐 cn-0192、嫩豆腐 cn-0193、内酯 cn-0194 |
| 鸡腿肉 | cn-0099 | 去皮生 cn-0098、去皮熟 cn-0099、带皮熟 cn-0100 |
| 牛腱子 | cn-0110 | |
| 鳕鱼 | cn-0165 | |
| 燕麦粥 | cn-0019 | |
| 全麦吐司 | cn-0069 | |
| 馒头 | cn-0038 | |
| 面条 | cn-0023 | 白面 cn-0023、荞麦 cn-0021、全麦 cn-0025、意面 cn-0027 |
| 玉米 | cn-0079 | 甜玉米 cn-0079、糯玉米 cn-0080 |
| 紫薯 | cn-0075 | |
| 土豆 | cn-0076 | |
| 牛奶 | cn-0145 | 全脂 cn-0145、低脂 cn-0146、脱脂 cn-0147 |
| 无糖豆浆 | cn-0205 | |
| 西兰花 | cn-0210 | |
| 西红柿 | cn-0230 | |
| 黄瓜 | cn-0229 | |
| 生菜 | cn-0214 | |
| 菠菜 | cn-0212 | |
| 胡萝卜 | cn-0236 | |
| 香蕉 | cn-0267 | |
| 苹果 | cn-0266 | |
| 橙子 | cn-0268 | |
| 蓝莓 | cn-0275 | |
| 牛油果 | cn-0293 | |
| 巴旦木 | cn-0309 | |
| 蛋白粉 | cn-0158 | 浓缩 cn-0158、分离 cn-0159 |
| 美式咖啡 | cn-0416 | |

短名只用来显示。记到饮食里的 `name` 仍然用 `BuiltinFood.displayName`，否则 `DietFoodKey` 变了，历史和「上次份量」会断。

### 1.3 个数的计算（新文件 `DietCount.swift`，纯函数，先写测试）

```swift
enum DietCount {
    /// 小件（鸡蛋、吐司）每次加 1，大件（一块鸡胸、一碗饭）每次加半份
    static func step(unitGrams: Double) -> Double { unitGrams >= 100 ? 0.5 : 1 }

    /// 克数正好是整步数就返回个数，否则 nil（说明是按克数填的）
    static func count(grams: Double, unitGrams: Double?) -> Double? {
        guard let ug = unitGrams, ug > 0, grams > 0 else { return nil }
        let s = step(unitGrams: ug)
        let n = (grams / ug / s).rounded() * s
        return n > 0 && abs(n * ug - grams) < 0.6 ? n : nil
    }

    static func text(_ n: Double) -> String {
        n == n.rounded() ? "\(Int(n))" : String(format: "%.1f", n)
    }

    /// 存进 MealEntry.unitLabel，例如「3 个」「1.5 块」
    static func label(_ n: Double, unit: String) -> String { "\(text(n)) \(unit)" }
}
```

- 没有单位的食物按克数加减：起始 100 g，每次 50 g，显示「100 g」。
- 上限沿用现在的 1000 g；减到 0 就从餐盘里拿掉。
- 食物数据里的 `unit` 只有中文。加 `DietUnit.display(_ zh: String) -> String`，英文环境映射：个 pc、块 piece、碗 bowl、杯 cup、份 serving、片 slice、根 pc、勺 scoop、盒 carton、罐 can、瓶 bottle、包 / 袋 / 小包 pack、把 handful、颗 pc、串 skewer，其余 serving。网格、份量页、记录里都用它，中文照原样。

### 1.4 份量页（`DietPortionSheet.swift`）

有单位的食物从上到下：

1. 顶部图。个数不超过 5 就画那么多个，重叠排开，半份画半张；超过 5 只画 1 个加「×N」。鸡蛋用 `foodart_egg1`。用户拍过照片的只显示照片。
2. 大热量数字，下面一行「3 个约 150 g」。
3. 个数卡：左右 60pt 圆形减号 / 加号，中间大数字加单位；下面快捷：步长 1 的给 1 2 3 4 5，步长 0.5 的给 半、1、1.5、2。
4. 「个头」：只有鸡蛋（id cn-0135、cn-0136、cn-0139）显示，小 / 中 / 大 = 单位克数 × 0.8 / 1 / 1.2（水煮蛋就是 40 / 50 / 60 g）。
5. 「做法」：`variants` 非空才显示，每个下面写每 100 g 的热量。换做法时个数不变，名称、营养、单位克数、`foodKey` 一起换。
6. 「想更准 · 按克数填」：点了展开现有的刻度尺和 4 个克数按钮。没有单位的食物、或进来时 `DietCount.count` 是 nil 的，直接用克数模式。
7. 蛋白 / 碳水 / 脂肪三栏，然后是「记到」和「时间」（都保留）。

选中态用强调色淡底加描边，页面上只有「放进餐盘 / 保存」一个粉色大按钮。去掉这一页预设按钮和刻度针的发光阴影（ui-rules 第 6 条）。

`DietPortionSubject` 改动：

- 加 `variants` 和 `builtinId`，`foodKey`、`name`、`per100`、`unitName`、`unitGrams` 会跟着做法变，所以放进 `@State` 的当前选择里，确认时用当前选择生成 `DietTrayItem`。
- `fromMealEntry`、`fromFrequent` 在 `linkedFood == nil` 时，用名字到 `FoodDatabase.items`（`displayName` 相同）里补上单位。现在这里是 nil，不补的话编辑一条「3 个鸡蛋」会退回克数。
- 编辑记录时换了做法，`DietView` 里 `.editMealEntry` 的回调也要更新名称和营养。给 `Store` 加 `replaceMealEntry(id:with:)`，保留原来的 id 和日期。

---

## PR 2：食物库网格（`DietTabsViews.swift`、`DietAddSheet.swift`）

新文件 `DietFoodPicker.swift`，食物库分栏和添加面板**共用这一个组件**，不要写两份。餐盘（tray）的加减、汇总、提交也从 `DietAddSheet` 抽出来放进 `DietTrayModel`（`ObservableObject`）。

### 2.1 布局

- 搜索框（占位「搜 2,210 种食物」，数字取 `foodDB.items.count`，没有时写「搜食物」）+ 拍照 + 扫条码，点按区 44pt。添加面板的「只记热量」也保留，放在搜索框下面一行。
- 横向分类：常吃、我的、肉蛋、主食、蔬菜、水果、奶豆、其他。选中的黑底白字（夜间反过来），不用粉色。
- 3 列网格，`LazyVGrid`，间距 10。字号放大到辅助功能档时改 2 列。
- 卡片：图 82pt、短名 16 半粗、「1 个 · 72 kcal」13 灰、底部整宽按钮。没选是灰底加号；选了变成「− 2 ＋」，卡片加 2pt 强调色描边。按钮看起来 36pt 高，点按区要到 44pt。
- 点卡片上半部进份量页，点加号直接加。
- 底部餐盘条：「3 样 · 565 kcal / 蛋白 63 g」+ 粉色「记入晚餐」。点左边打开现有的 `DietTrayDetailSheet`。没选东西时不显示。

### 2.2 各分类放什么

- **常吃**：`frequentDietFoods(for: 当前餐次)`，接 `recentDietFoods`，再用 1.2 的表补满，按 `foodKey` 去重，最多 30 个。新用户直接看到 1.2 的表。
- **我的**：现有「我的食物」列表原样搬进来，左滑删除 / 编辑、撤销、「拍热量表导入」和导入核对都保留。行右侧加同样的加减按钮。
- **肉蛋 / 主食 / 蔬菜 / 水果 / 奶豆 / 其他**：先放 1.2 里属于这类的，再放库里 `src == "cn"` 且有 `unitGrams` 的。其余的靠搜索。

```swift
// FoodArtCategory → 分类
肉蛋: egg chicken beef pork seafood      主食: rice noodle bread oats
蔬菜: leafy cruciferous veggie           水果: fruit
奶豆: dairy cheese soy                   其他: nuts drink snack protein capsule plate
```

`FoodArt.category` 每次要比几百个关键词，2,210 条不能在 `body` 里算。食物库加载或更新后用 `Task.detached` 算一次，结果按分类缓存在 `FoodDatabase`。

- **搜索**：有字时网格换成现有的结果列表（我的食物 + 常见食物），行右侧用同样的加减按钮。
- 库没下载成功时，保留现在的「需要联网下载一次 · 重试」。

### 2.3 加减规则

- 第一次点加号：有「上次份量」就用上次的，没有就 1 个单位。之后每次加减一步。
- 上次是克数、除不成整步的，显示「180 g」，再加减时每次 50 g。
- 食物库分栏的餐盘记到顶栏选中的那天、`DietMeal.currentMeal()` 那一餐；餐盘条的餐次可以点开换。提交后切回「今日」并展开那一餐。
- 有未提交的餐盘时切分栏不丢；离开饮食页才清空。

---

## PR 3：饮食页方案 A（`DietViews.swift`、`DietTodayViews.swift`）

从上到下：

1. **顶栏**：返回、「饮食」20 号粗体、日期胶囊、目标、「…」（问大队长，保留）。去掉单独一行的 34 号大标题和日期小字；日期胶囊不是今天时显示日期。食物库分栏右上角是粉色加号（手动添加，现有功能）。
2. **分段控件**：不变，仍可左右滑。
3. **总览卡**：直接用 `claude/diet-ring-tap` 的 `DietOverviewCard`，点法不动。
4. **「点一下，记到晚餐」**：新卡片，横向滚动。
5. **四餐卡**：每行「早餐 466 kcal」，下面是食物名（带个数，如「鸡蛋 2 个、燕麦粥」）；右侧最多 3 张 42pt 食物图叠放，再是 44pt 加号。没记的餐显示「照昨天记 · 3 样 612 kcal」，当前这餐的加号是粉色，去掉它的发光阴影。点行展开、左滑删除、撤销都保留。

### 3.1 「点一下就记」

- 内容和 2.2 的「常吃」同一个来源，取前 8 个；右上角「全部食物」切到食物库分栏。
- 蛋白建议并进这一排：`proteinSuggestion` 有结果时，把它放在第一个，小字写「补蛋白 47 g」。原来单独的建议卡去掉，算法和 `dismissedSuggestionKeys` 不变。
- 点一下：`Haptic.success()`，马上记进当前餐，图右下角的加号变成这一餐已记的个数，底部 `UndoBar` 显示「已记鸡蛋 1 个」和撤销。
- 份量：上次份量，没有就 1 个单位。
- 同一天同一餐里同一种食物再点一次，是给**原来那条**加一步，不新增一条。总营养要用食物的 `per100` 重新算，不要用 `updateMealEntry`：它从四舍五入后的总量反推每 100 g，点几次就会偏（1 个鸡蛋存 72 kcal，反推成 144，3 个会算成 216，应该是 215）。加一个：

```swift
/// 按食物原始 per100 重算，避免连点累计误差
func setMealEntryPortion(id: UUID, grams: Double, per100: Nutrition, unitLabel: String?)
```

- 撤销恢复到点之前：新增的删掉，加量的改回原来的整条 `MealEntry`。
- 长按打开份量页。
- 看以前的日期时标题写「点一下，记到 12月27日晚餐」，记到那一天。

---

## 测试（加在 `XTrainingTests`）

- `DietCount`：鸡蛋步长 1、鸡胸步长 0.5；150 g / 50 g = 3；225 g / 150 g = 1.5；180 g / 50 g = nil；标签「3 个」「1.5 块」。
- 选图：虾仁 → shrimp，牛油果 → avocado，馒头 → mantou，希腊酸奶 → yogurt，未知 → plate；现有 `testFoodArtCategoryMapping` 不改就能过。
- 打包的每个 `foodart_*` 都能 `UIImage(named:)` 加载。
- 常吃列表：去重、历史在前、空历史时等于 1.2 的表、缺 id 时跳过。
- 一点就记：连点鸡蛋 3 次只有一条记录，150 g、215 kcal、「3 个」；撤销一次回到 2 个；昨天的记录不受影响。
- 编辑「3 个鸡蛋」时份量页是个数模式且为 3；换做法后名称和营养都更新，id 和日期不变。
- 圆环相关的现有测试（`testDietRingNumberMatchesArc`、`testDietMacroRankedByAmount`）继续通过，UI 截图流程 `diet-ring-flow` 继续通过。

## 截图

在 `ScreenshotTests` 里加 `diet-library`（网格，已选 3 样）、`diet-count-egg`、`diet-count-chicken`，更新 `diet-v4-today`。演示数据用 `DietFoodDBDemo.sampleBuiltinFoods()`，把 1.2 表里截图要用到的食物补进去，数值照 `foods.json`。

## 验收清单（Claude 用）

PR 1
- [ ] 31 张图都进了包，白天夜间都清楚；自己拍的照片仍优先
- [ ] 记 3 个鸡蛋：打开、点 3、放进餐盘，共 3 下
- [ ] 鸡胸肉换做法，个数不变，热量跟着变
- [ ] 「按克数填」还能用；没有单位的食物直接是克数
- [ ] 旧记录点开编辑，个数对，保存后总热量不漂
- [ ] 英文界面没有中文单位

PR 2
- [ ] 不搜索就能看到鸡蛋、鸡胸肉
- [ ] 食物库和添加面板是同一个组件
- [ ] 我的食物、导入热量表、扫码、拍照、只记热量、左滑删除撤销都还在
- [ ] 分类计算不在主线程，滑动不卡
- [ ] 没网、库是空的时候有重试

PR 3
- [ ] 圆环、营养条、目标三处点法都在
- [ ] 点一下就记、再点加一个、撤销都对，连点 3 次热量是 215
- [ ] 照昨天记、展开、左滑删除、问大队长都在
- [ ] 一页只有一个粉色大按钮，没有发光阴影，最小字号 12
- [ ] iPhone SE 和最大字号不挤、不截断
- [ ] 每个 PR 单测全过，有白天和夜间截图
