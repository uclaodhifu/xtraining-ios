import SwiftUI

// MARK: - 食物选择（食物库分栏和添加面板共用）：搜索 / 分类 / 图片网格 / 餐盘

struct DietFoodPicker: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var tray: DietTrayModel
    @ObservedObject var flow: DietFlowModel
    @ObservedObject private var foodDB = FoodDatabase.shared

    let day: String
    /// 食物库分栏：有导入热量表，餐盘条上能换餐次；添加面板的餐次在顶上换
    var isLibrary: Bool
    let onScan: () -> Void
    let onBarcode: () -> Void
    let onCommitted: (DietMeal) -> Void

    enum Chip: Hashable {
        case usual, mine, group(DietFoodGroup)

        static var all: [Chip] { [.usual, .mine] + DietFoodGroup.allCases.map { .group($0) } }

        var title: String {
            switch self {
            case .usual: return AppLang.isChinese ? "常吃" : "Usual"
            case .mine: return AppLang.isChinese ? "我的" : "Mine"
            case .group(let g): return g.title
            }
        }

        var identifier: String {
            switch self {
            case .usual: return "dietChip_usual"
            case .mine: return "dietChip_mine"
            case .group(let g): return "dietChip_\(g.rawValue)"
            }
        }
    }

    @State private var chip: Chip = .usual
    @State private var usual: [DietPickItem] = []
    @State private var searchText = ""
    @State private var query = ""
    @State private var results: [BuiltinFood] = []
    @State private var resultLimit = 50

    @State private var portionSubject: DietPortionSubject? = nil
    @State private var showTrayDetail = false
    @State private var showQuickKcal = false
    @State private var showNewFood = false
    @State private var editingFood: FoodItem? = nil
    @State private var editingPendingItem: FoodItem? = nil
    @State private var deleteUndo: UndoItem? = nil
    @State private var pendingPhotoToDelete: String? = nil

    private var builder: DietPickBuilder { DietPickBuilder(store: store, db: foodDB) }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var bottomSpace: CGFloat { tray.items.isEmpty ? 32 : 112 }

    private var usualKey: String { "\(day)|\(tray.meal.rawValue)|\(foodDB.items.count)|\(store.foods.count)" }

    var body: some View {
        VStack(spacing: 10) {
            searchRow.padding(.horizontal, 16)
            if !isSearching { chipRow }
            content
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                UndoBar(item: $deleteUndo)
                if !tray.items.isEmpty {
                    trayBar.transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.bottom, 10)
        }
        .animation(Motion.reduce ? .easeOut(duration: 0.16) : .spring(response: 0.32, dampingFraction: 0.84), value: tray.items.isEmpty)
        .task(id: usualKey) { usual = builder.usual(for: tray.meal) }
        .task(id: "\(searchText)|\(foodDB.items.count)") { await runSearch() }
        .onAppear { handleFlowRequests() }
        .onChange(of: flow.demoEditingFood) { _, _ in handleFlowRequests() }
        .onChange(of: flow.demoPickedFood?.food.id) { _, _ in handleFlowRequests() }
        .onChange(of: flow.pendingImportItems.count) { old, new in
            if isLibrary, new > old { chip = .mine }
        }
        .onChange(of: deleteUndo?.id) { oldID, newID in
            if oldID != nil && newID == nil, let file = pendingPhotoToDelete {
                FoodPhotoStore.shared.delete(file)
                pendingPhotoToDelete = nil
            }
        }
        .sheet(item: $portionSubject) { subject in
            DietPortionSheet(subject: subject) { tray.upsert($0) }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showQuickKcal) {
            DietQuickKcalSheet(meal: tray.meal) { tray.upsert($0) }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showTrayDetail) {
            DietTrayDetailSheet(
                meal: tray.meal,
                tray: $tray.items,
                onEditItem: { item in
                    showTrayDetail = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        portionSubject = builder.subject(tray: item)
                    }
                },
                onCommit: {
                    showTrayDetail = false
                    commit()
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showNewFood) {
            FoodEditorSheet(editingFood: nil) { _ in }
                .presentationDetents([.large])
        }
        .sheet(item: $editingFood) { food in
            FoodEditorSheet(editingFood: food) { _ in }
                .presentationDetents([.large])
        }
        .sheet(item: $editingPendingItem) { item in
            DietPendingFoodEditSheet(item: item) { updated in
                if let idx = flow.pendingImportItems.firstIndex(where: { $0.id == updated.id }) {
                    flow.pendingImportItems[idx] = updated
                }
                Haptic.success()
            }
            .presentationDetents([.medium, .large])
        }
    }

    // MARK: 搜索

    private var searchPlaceholder: String {
        let n = foodDB.items.count
        guard n > 0 else { return AppLang.isChinese ? "搜食物" : "Search foods" }
        let text = DietFmt.kcalComma(Double(n))
        return AppLang.isChinese ? "搜 \(text) 种食物" : "Search \(text) foods"
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(searchPlaceholder, text: $searchText)
                    .font(.system(size: 15))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("dietFoodSearchField")
                if !searchText.isEmpty {
                    Button {
                        Haptic.tap()
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppLang.isChinese ? "清空" : "Clear")
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .frame(height: 44)
            .dietCardSurface(cornerRadius: 22, shadowEnabled: false)

            GlassCircleButton(systemName: "camera", size: 44, iconSize: 16) {
                Haptic.tap()
                onScan()
            }
            .accessibilityLabel(AppLang.isChinese ? "拍营养成分表" : "Scan nutrition label")
            .accessibilityIdentifier("dietScanButton")

            GlassCircleButton(systemName: "barcode.viewfinder", size: 44, iconSize: 17) {
                Haptic.tap()
                onBarcode()
            }
            .accessibilityLabel(AppLang.isChinese ? "扫条码" : "Scan barcode")
            .accessibilityIdentifier("dietBarcodeScanButton")

            GlassCircleButton(systemName: "bolt", size: 44, iconSize: 16) {
                Haptic.tap()
                showQuickKcal = true
            }
            .accessibilityLabel(AppLang.isChinese ? "只记热量" : "Calories only")
            .accessibilityIdentifier("dietQuickKcalButton")
        }
    }

    private func runSearch() async {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            query = ""
            results = []
            resultLimit = 50
            return
        }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        let snapshot = foodDB.items
        let found = await Task.detached(priority: .userInitiated) {
            FoodDatabase.search(q, in: snapshot, limit: 250)
        }.value
        guard !Task.isCancelled else { return }
        results = found
        query = q
        resultLimit = 50
    }

    /// 扫码认出我的食物、截图演示会从 flow 里传进来
    private func handleFlowRequests() {
        if isLibrary, !flow.pendingImportItems.isEmpty { chip = .mine }
        if let q = flow.demoLibrarySearchQuery {
            searchText = q
            flow.demoLibrarySearchQuery = nil
        }
        if let food = flow.demoEditingFood {
            editingFood = food
            flow.demoEditingFood = nil
        }
        if let picked = flow.demoPickedFood {
            portionSubject = builder.subject(pick: builder.pick(food: picked.food), meal: tray.meal)
            flow.demoPickedFood = nil
        }
    }

    // MARK: 分类

    private var chipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Chip.all, id: \.self) { item in
                    let on = chip == item
                    Button {
                        Haptic.tap(.light)
                        withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy(duration: 0.2)) { chip = item }
                    } label: {
                        Text(verbatim: item.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(on ? Color(.systemBackground) : Color.primary)
                            .padding(.horizontal, 15)
                            .frame(height: 36)
                            .background(Capsule().fill(on ? Color.primary : DietPalette.chipFill(scheme)))
                            .frame(height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier(item.identifier)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: 内容

    @ViewBuilder
    private var content: some View {
        if isSearching {
            searchList
        } else {
            switch chip {
            case .mine:
                mineList
            case .usual:
                grid(empty: usual.isEmpty) {
                    ForEach(usual) { tile($0) }
                }
            case .group(let group):
                let foods = foodDB.groups[group] ?? []
                grid(empty: foods.isEmpty) {
                    ForEach(foods) { tile(builder.pick(builtin: $0)) }
                }
                .id(group)
            }
        }
    }

    private func grid<Tiles: View>(empty: Bool, @ViewBuilder tiles: () -> Tiles) -> some View {
        ScrollView(showsIndicators: false) {
            if empty || foodDB.items.isEmpty { downloadHint.padding(.horizontal, 16) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                tiles()
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, bottomSpace)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder
    private var downloadHint: some View {
        if foodDB.items.isEmpty {
            HStack(spacing: 10) {
                if foodDB.needsInitialNetwork {
                    Text(AppLang.isChinese ? "常见食物需要联网下载一次" : "Common foods need one download")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                    Button(AppLang.isChinese ? "重试" : "Retry") {
                        Haptic.tap()
                        Task { await foodDB.refreshIfNeeded(force: true) }
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(HomeChipColor.nutrition)
                    .frame(minWidth: 44, minHeight: 44)
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }

    private func tile(_ pick: DietPickItem) -> some View {
        DietFoodTile(
            pick: pick,
            amount: tray.item(for: pick)?.amountText,
            onOpen: { open(pick) },
            onStep: { step(pick, up: $0) }
        )
        .equatable()
        .contextMenu { pickMenu(pick) }
    }

    @ViewBuilder
    private func pickMenu(_ pick: DietPickItem) -> some View {
        if let fid = pick.foodId, let food = store.foods.first(where: { $0.id == fid }) {
            Button {
                Haptic.tap()
                editingFood = food
            } label: {
                Label(AppLang.isChinese ? "编辑" : "Edit", systemImage: "pencil")
            }
            Button(role: .destructive) {
                deleteFoodWithUndo(food)
            } label: {
                Label(AppLang.isChinese ? "删除" : "Delete", systemImage: "trash")
            }
        } else if let bid = pick.builtinId, let food = foodDB.byId[bid],
                  !store.foods.contains(where: { DietFoodKey.normalizedName($0.name) == DietFoodKey.normalizedName(food.displayName) }) {
            Button {
                Haptic.success()
                let mine = food.toFoodItem()
                store.upsertFood(mine)
                deleteUndo = UndoItem(message: AppLang.isChinese ? "已存到我的食物" : "Saved to My Foods") {
                    store.deleteFood(id: mine.id)
                }
            } label: {
                Label(AppLang.isChinese ? "存到我的食物" : "Save to My Foods", systemImage: "square.and.arrow.down")
            }
        }
    }

    private func open(_ pick: DietPickItem) {
        Haptic.tap()
        // 已经在餐盘里的，点开是改那一份
        if let item = tray.item(for: pick) {
            portionSubject = builder.subject(tray: item)
        } else {
            portionSubject = builder.subject(pick: pick, meal: tray.meal)
        }
    }

    private func step(_ pick: DietPickItem, up: Bool) {
        Haptic.tap(.light)
        withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy(duration: 0.2)) {
            tray.bump(pick, up: up)
        }
    }

    // MARK: 列表（我的 / 搜索结果）

    private var rowBackground: Color {
        scheme == .dark ? Color(white: 0.11) : Color.white
    }

    private func styled<Rows: View>(_ list: Rows) -> some View {
        list
            .listStyle(.insetGrouped)
            .listSectionSpacing(12)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 2, for: .scrollContent)
            .contentMargins(.bottom, bottomSpace, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .textCase(nil)
    }

    private var mineList: some View {
        styled(List {
            // 拆热量表要用 AI key，没有大队长的上架版不显示
            if isLibrary && FeatureFlags.coachChat { importSections }
            Section {
                if store.foods.isEmpty {
                    Text(AppLang.isChinese ? "拍过的、扫过的和自己加的食物都在这里" : "Foods you scan or add show up here")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ForEach(store.foods) { myFoodRow($0) }
                }
                Button {
                    Haptic.tap()
                    showNewFood = true
                } label: {
                    Label(AppLang.isChinese ? "自己加一种" : "Add your own", systemImage: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dietNewFoodButton")
            } header: {
                sectionTitle(AppLang.isChinese ? "我的食物 · \(store.foods.count)" : "My Foods · \(store.foods.count)")
            }
            .listRowBackground(rowBackground)
        })
    }

    private var matchedMine: [FoodItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.foods.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.source.localizedCaseInsensitiveContains(q)
        }
    }

    private var searchList: some View {
        let mine = matchedMine
        let shown = Array(results.prefix(resultLimit))
        return styled(List {
            if !mine.isEmpty {
                Section {
                    ForEach(mine) { myFoodRow($0) }
                } header: {
                    sectionTitle(AppLang.isChinese ? "我的食物 · \(mine.count)" : "My Foods · \(mine.count)")
                }
                .listRowBackground(rowBackground)
            }
            if !shown.isEmpty {
                Section {
                    ForEach(shown) { food in
                        row(exactPick(food), name: food.displayName)
                            .onAppear {
                                if food.id == shown.last?.id, resultLimit < results.count { resultLimit += 50 }
                            }
                    }
                } header: {
                    sectionTitle(AppLang.isChinese ? "常见食物 · \(results.count)" : "Common Foods · \(results.count)")
                } footer: {
                    Text(
                        AppLang.isChinese
                            ? "常见食物数据：《中国食物成分表》整理、USDA FoodData Central"
                            : "Common food data: China Food Composition Table (curated), USDA FoodData Central"
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
                .listRowBackground(rowBackground)
            }
            if foodDB.items.isEmpty {
                downloadHint.listRowBackground(rowBackground)
            } else if mine.isEmpty && shown.isEmpty && !query.isEmpty {
                VStack(spacing: 14) {
                    Text(AppLang.isChinese ? "没找到「\(query)」" : "No results for \"\(query)\"")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        emptyAction(AppLang.isChinese ? "自己加" : "Add it", icon: "plus") { showNewFood = true }
                        emptyAction(AppLang.isChinese ? "只记热量" : "Calories only", icon: "bolt") { showQuickKcal = true }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .listRowBackground(rowBackground)
            }
        })
    }

    private func exactPick(_ food: BuiltinFood) -> DietPickItem {
        var pick = builder.pick(builtin: food)
        pick.exactOnly = true
        return pick
    }

    private func emptyAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .background(Capsule().fill(DietPalette.chipFill(scheme)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func row(_ pick: DietPickItem, name: String) -> some View {
        DietPickRow(
            pick: pick,
            name: name,
            amount: tray.item(for: pick)?.amountText,
            onOpen: { open(pick) },
            onStep: { step(pick, up: $0) }
        )
        .equatable()
        .contextMenu { pickMenu(pick) }
    }

    private func myFoodRow(_ food: FoodItem) -> some View {
        row(builder.pick(food: food), name: food.name)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) {
                    deleteFoodWithUndo(food)
                } label: {
                    Label(AppLang.isChinese ? "删除" : "Delete", systemImage: "trash")
                }
                Button {
                    Haptic.tap()
                    editingFood = food
                } label: {
                    Label(AppLang.isChinese ? "编辑" : "Edit", systemImage: "pencil")
                }
                .tint(.secondary)
            }
    }

    // MARK: 拍热量表导入

    @ViewBuilder
    private var importSections: some View {
        Section {
            Button {
                Haptic.tap()
                flow.launchScan(mode: .calorieTableImport, preferCameraDirectly: false)
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "camera")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color(.tertiarySystemFill)))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(AppLang.isChinese ? "拍热量表导入" : "Import Calorie Chart")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(AppLang.isChinese ? "食堂、外卖菜单都行，一次拆成多种食物" : "Canteen or menu chart, split into items")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dietImportChartButton")
        }
        .listRowBackground(rowBackground)

        if !flow.pendingImportItems.isEmpty {
            Section {
                ForEach(flow.pendingImportItems) { item in
                    Button {
                        Haptic.tap()
                        editingPendingItem = item
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name)
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(item.edited.contains("name") ? HomeChipColor.nutrition : .primary)
                                    .lineLimit(1)
                                Text(pendingSubtitle(item))
                                    .font(.system(size: 13))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Text("\(Int(item.displayRefKcal.rounded()))")
                                .font(.system(size: 17, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(item.edited.contains("kcal") ? HomeChipColor.nutrition : .primary)
                        }
                        .padding(.vertical, 1)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            deletePendingImportWithUndo(item)
                        } label: {
                            Label(AppLang.isChinese ? "删除" : "Delete", systemImage: "trash")
                        }
                    }
                }
            } header: {
                HStack {
                    let title = flow.pendingImportTitle.isEmpty ? (AppLang.isChinese ? "热量表" : "Chart") : flow.pendingImportTitle
                    Text(
                        AppLang.isChinese
                            ? "\(title) · 刚导入 \(flow.pendingImportItems.count) 种"
                            : "\(title) · \(flow.pendingImportItems.count) imported"
                    )
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    Spacer()
                    Text(AppLang.isChinese ? "核对后保存" : "Review & save")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .textCase(nil)
            } footer: {
                Text(AppLang.isChinese ? "左滑删除，点数字改；红色是你改过的" : "Swipe left to remove, tap to edit; red marks your edits")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(rowBackground)

            Section {
                AccentCapsuleButton(
                    title: AppLang.isChinese
                        ? "保存 \(flow.pendingImportItems.count) 种到食物库"
                        : "Save \(flow.pendingImportItems.count) Items to Library",
                    height: 52
                ) {
                    for item in flow.pendingImportItems {
                        store.upsertFood(item)
                    }
                    withAnimation {
                        flow.pendingImportItems = []
                        flow.pendingImportTitle = ""
                    }
                    Haptic.success()
                }
                .accessibilityIdentifier("dietSaveImportedButton")
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowBackground(Color.clear)
            }
        }
    }

    private func deletePendingImportWithUndo(_ item: FoodItem) {
        guard let idx = flow.pendingImportItems.firstIndex(where: { $0.id == item.id }) else { return }
        Haptic.tap()
        let removed = flow.pendingImportItems.remove(at: idx)
        let msg = AppLang.isChinese ? "已删除 \(removed.name)" : "Deleted \(removed.name)"
        deleteUndo = UndoItem(message: msg) {
            guard !flow.pendingImportItems.contains(where: { $0.id == removed.id }) else { return }
            let at = min(idx, flow.pendingImportItems.count)
            withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
                flow.pendingImportItems.insert(removed, at: at)
            }
        }
    }

    private func deleteFoodWithUndo(_ food: FoodItem) {
        if let prevPhoto = pendingPhotoToDelete {
            FoodPhotoStore.shared.delete(prevPhoto)
            pendingPhotoToDelete = nil
        }
        Haptic.tap()
        var token: Store.DeletedFoodUndo?
        withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
            token = store.deleteFoodForUndo(id: food.id)
        }
        guard let token else { return }
        pendingPhotoToDelete = token.food.photoFile
        let msg = AppLang.isChinese ? "已删除 \(food.name)" : "Deleted \(food.name)"
        deleteUndo = UndoItem(message: msg) {
            pendingPhotoToDelete = nil
            withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
                store.restoreFood(token)
            }
        }
    }

    private func pendingSubtitle(_ item: FoodItem) -> String {
        if let g = item.unitGrams, g > 0 {
            let u = DietUnit.display(item.unitName ?? "份")
            return "1 \(u) · \(fmtNum(g)) g"
        }
        return AppLang.isChinese ? "每 100 g" : "per 100 g"
    }

    // MARK: 餐盘条

    private var trayBar: some View {
        let total = tray.totals
        let shape = RoundedRectangle(cornerRadius: 32, style: .continuous)
        return HStack(spacing: 8) {
            Button {
                Haptic.tap()
                showTrayDetail = true
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        AppLang.isChinese
                            ? "\(tray.items.count) 样 · \(Int(total.kcal.rounded())) kcal"
                            : "\(tray.items.count) items · \(Int(total.kcal.rounded())) kcal"
                    )
                    .font(.system(size: 17, weight: .bold))
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                    Text(AppLang.isChinese ? "蛋白 \(Int(total.protein.rounded())) g" : "Protein \(Int(total.protein.rounded())) g")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dietTraySummaryButton")

            if isLibrary {
                Menu {
                    ForEach(DietMeal.allCases) { meal in
                        Button {
                            Haptic.tap()
                            tray.meal = meal
                        } label: {
                            if meal == tray.meal {
                                Label(meal.title, systemImage: "checkmark")
                            } else {
                                Text(meal.title)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(DietPalette.chipFill(scheme)))
                        .contentShape(Circle())
                }
                .accessibilityLabel(AppLang.isChinese ? "换餐次" : "Change meal")
                .accessibilityIdentifier("dietTrayMealMenu")
            }

            DietAccentPillButton(
                title: AppLang.isChinese ? "记入\(tray.meal.title)" : "Log \(tray.meal.title)",
                height: 48,
                fontSize: 16,
                horizontalPadding: 18,
                fullWidth: false,
                action: commit
            )
            .fixedSize()
            .accessibilityIdentifier("dietTrayCommitButton")
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassSurface(in: shape)
        .padding(.horizontal, 16)
        .frame(maxWidth: 720)
    }

    private func commit() {
        guard !tray.items.isEmpty else { return }
        Haptic.success()
        onCommitted(tray.commit(to: store, day: day))
    }
}

// MARK: - 加减按钮（没选时是一个加号）

struct DietStepperPill: View {
    let amount: String?
    let name: String
    let identifier: String
    let onStep: (Bool) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let amount {
                HStack(spacing: 0) {
                    side("minus", up: false)
                    Text(verbatim: amount)
                        .font(.system(size: 15, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("dietAmount_\(identifier)")
                    side("plus", up: true)
                }
            } else {
                Button { onStep(true) } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppLang.isChinese ? "加\(name)" : "Add \(name)")
                .accessibilityIdentifier("dietAdd_\(identifier)")
            }
        }
        .frame(height: 44)
        .background {
            Capsule()
                .fill(amount == nil ? DietPalette.chipFill(scheme) : HomeChipColor.nutrition.opacity(0.12))
                .frame(height: 36)
        }
    }

    private func side(_ icon: String, up: Bool) -> some View {
        Button { onStep(up) } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(HomeChipColor.nutrition)
                .frame(width: 36, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(up ? (AppLang.isChinese ? "加\(name)" : "Add \(name)") : (AppLang.isChinese ? "减\(name)" : "Remove \(name)"))
        .accessibilityIdentifier("\(up ? "dietAdd" : "dietMinus")_\(identifier)")
    }
}

// MARK: - 网格里的一格

struct DietFoodTile: View, Equatable {
    let pick: DietPickItem
    let amount: String?
    let onOpen: () -> Void
    let onStep: (Bool) -> Void

    static func == (lhs: DietFoodTile, rhs: DietFoodTile) -> Bool {
        lhs.pick == rhs.pick && lhs.amount == rhs.amount
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 4) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 3) {
                    FoodThumb(name: pick.name, alias: pick.alias, photoFile: pick.photoFile, size: 76, showsTile: false)
                        .equatable()
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 4)
                    Text(verbatim: pick.shortName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(verbatim: "\(pick.startText) · \(pick.startKcal) kcal")
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(AppLang.isChinese ? "选几个和做法" : "Choose amount and type")
            .accessibilityIdentifier("dietTile_\(pick.builtinId ?? pick.name)")

            DietStepperPill(amount: amount, name: pick.shortName, identifier: pick.builtinId ?? pick.name, onStep: onStep)
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .dietCardSurface(cornerRadius: 20, shadowEnabled: false)
        .overlay(shape.strokeBorder(amount == nil ? Color.clear : HomeChipColor.nutrition, lineWidth: 2))
    }
}

// MARK: - 列表里的一行

struct DietPickRow: View, Equatable {
    let pick: DietPickItem
    let name: String
    let amount: String?
    let onOpen: () -> Void
    let onStep: (Bool) -> Void

    static func == (lhs: DietPickRow, rhs: DietPickRow) -> Bool {
        lhs.pick == rhs.pick && lhs.name == rhs.name && lhs.amount == rhs.amount
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    FoodThumb(name: pick.name, alias: pick.alias, photoFile: pick.photoFile, size: 44)
                        .equatable()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: name)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.primary)
                        Text(verbatim: "\(pick.startText) · \(pick.startKcal) kcal")
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dietRow_\(pick.builtinId ?? pick.name)")

            DietStepperPill(amount: amount, name: name, identifier: pick.builtinId ?? pick.name, onStep: onStep)
                .frame(width: amount == nil ? 52 : 116)
        }
        .padding(.vertical, 2)
    }
}
