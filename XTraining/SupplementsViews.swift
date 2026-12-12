import SwiftUI
import PhotosUI
import UIKit

// MARK: - 2.7 首页身体数据补剂卡（首页只有一张：没吃完蓝、全部吃完变绿打勾）
struct SupplementHomeTile: View {
    enum TileState: Equatable {
        case empty
        case pending
        case done
    }

    static func state(total: Int, taken: Int) -> TileState {
        guard total > 0 else { return .empty }
        return taken >= total ? .done : .pending
    }

    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    var onOpenCabinet: () -> Void

    private var active: [Supplement] { store.activeSupplements }

    private var takenCount: Int {
        active.filter { store.intakeStatus(for: $0.id, on: Day.today) == .taken }.count
    }

    private var nextSlotItems: (slot: Supplement.Slot, items: [Supplement])? {
        for slot in Supplement.Slot.allCases {
            let pending = active.filter { $0.slot == slot && store.intakeStatus(for: $0.id, on: Day.today) == nil }
            if !pending.isEmpty {
                return (slot, pending)
            }
        }
        return nil
    }

    var body: some View {
        let total = active.count
        let done = takenCount
        let tileState = Self.state(total: total, taken: done)
        let isEmpty = tileState == .empty
        let allCompleted = tileState == .done
        let next = nextSlotItems
        let activeColor: Color = allCompleted ? TileColor.supplementDone : TileColor.supplementPending
        let segTotal = max(1, total)

        GlassCard(cornerRadius: 26, padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(
                        isEmpty
                            ? (AppLang.isChinese ? "补剂" : String(localized: "Supplements"))
                            : (AppLang.isChinese ? "补剂 · \(done)/\(total)" : "Supplements · \(done)/\(total)")
                    )
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    Spacer(minLength: 4)
                    // 右上角小圆圈：有待吃补剂时一键把「下一顿」全部打勾；为空或全部吃完时点进补剂柜
                    Button {
                        if let next {
                            Haptic.success()
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                store.markSlot(next.slot, status: .taken, on: Day.today)
                            }
                        } else {
                            Haptic.tap()
                            onOpenCabinet()
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(allCompleted ? TileColor.supplementDone : Color.clear)
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Circle().strokeBorder(
                                        allCompleted
                                            ? TileColor.supplementDone
                                            : (isEmpty ? Color.primary.opacity(0.25) : TileColor.supplementPending.opacity(0.6)),
                                        lineWidth: 1.5
                                    )
                                )
                            if allCompleted {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                            } else if isEmpty {
                                Image(systemName: "plus")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("supplementHomeActionButton")
                    .accessibilityLabel(AppLang.isChinese ? "勾选下一顿补剂" : "Mark Next Slot Taken")
                }

                if isEmpty {
                    Text(AppLang.isChinese ? "添加补剂" : String(localized: "Add Supplements"))
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(AppLang.isChinese ? "拍瓶子自动识别" : String(localized: "Scan bottle to add"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if allCompleted {
                    Text(AppLang.isChinese ? "今日已吃完" : String(localized: "All Done Today"))
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(TileColor.supplementDone)
                        .lineLimit(1)
                    Text(AppLang.isChinese ? "共 \(total) 种" : "\(total) items")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let next {
                    let firstNames = next.items.prefix(2).map(\.name).joined(separator: " ")
                    Text("\(next.slot.shortTitle) \(firstNames)")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(TileColor.supplementPending)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(store.supplementReminders.timeLabel(for: next.slot))
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(AppLang.isChinese ? "今日已处理" : "Handled Today")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(TileColor.supplementPending)
                        .lineLimit(1)
                    Text(AppLang.isChinese ? "共 \(total) 种" : "\(total) items")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                // N 段迷你进度条（没吃完蓝色，全部吃完绿色）
                HStack(spacing: 4) {
                    let segs = isEmpty ? 4 : min(segTotal, 10)
                    let filledSegs = isEmpty ? 0 : (allCompleted ? segs : Int(round(Double(done) / Double(segTotal) * Double(segs))))
                    ForEach(0..<segs, id: \.self) { i in
                        Capsule()
                            .fill(i < filledSegs ? activeColor : Color.primary.opacity(0.12))
                            .frame(height: 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .contentShape(Rectangle())
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: allCompleted)
        }
        .onTapGesture {
            Haptic.tap()
            onOpenCabinet()
        }
    }
}

// MARK: - 2.2 补剂柜主页面（照 app-refined 第 4 屏）
struct SupplementsCabinetView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var initialDemoModal: String? = nil   // "scan" | "dose" | "dietToast"

    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var pickedPhoto: PhotosPickerItem? = nil
    @State private var scanDraft: IdentScannedDraft? = nil
    @State private var editingDose: Supplement? = nil
    @State private var editingInfo: Supplement? = nil
    @State private var showReminderSettings = false
    @State private var restockToast: String? = nil
    @State private var dietSyncToast: MealEntry? = nil
    @State private var dietToastTask: Task<Void, Never>? = nil
    @State private var demoModalOpened = false
    @State private var cachedConflicts: [SupplementConflict] = []
    @State private var cachedOverLimits: [NutrientTotalSummary] = []

    private var active: [Supplement] { store.activeSupplements }

    private var remainingTodayCount: Int {
        active.filter { store.intakeStatus(for: $0.id, on: Day.today) == nil }.count
    }

    private func recomputeRules() {
        let cur = active
        cachedConflicts = SupplementRules.shared.detectConflicts(in: cur)
        cachedOverLimits = SupplementRules.shared.nutrientTotals(for: cur).filter(\.isOverLimit)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    topBar
                    headerTitle

                    if active.isEmpty {
                        emptyCard
                    } else {
                        slotSections
                        adherenceAndLowStockSection
                    }

                    disclaimerFooter
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, dietSyncToast == nil ? 32 : 108)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }

            if let entry = dietSyncToast {
                dietSyncToastBar(entry)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: dietSyncToast?.id)
        .background(PageBackground())
        .toolbar(.hidden, for: .navigationBar)
        .fullSwipeBack()
        .trackPerfPage("补剂柜")
        .photosPicker(isPresented: $showPhotoPicker, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self),
                   let ui = UIImage(data: d),
                   let cg = ui.cgImage {
                    let parsed = await SupplementBottleParser.recognizeImage(cg)
                    scanDraft = IdentScannedDraft(draft: parsed)
                }
                pickedPhoto = nil
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            SupplementCameraSheet { img in
                showCamera = false
                guard let cg = img?.cgImage else { return }
                Task {
                    let parsed = await SupplementBottleParser.recognizeImage(cg)
                    scanDraft = IdentScannedDraft(draft: parsed)
                }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $scanDraft) { wrapper in
            SupplementScanResultView(initial: wrapper.draft) { created in
                store.upsertSupplement(created)
                Haptic.success()
            }
        }
        .sheet(item: $editingDose) { supp in
            SupplementDoseView(supplement: supp) { updated in
                store.upsertSupplement(updated)
                Haptic.success()
            }
        }
        .sheet(item: $editingInfo) { supp in
            SupplementScanResultView(editingExisting: supp) { updated in
                store.upsertSupplement(updated)
                Haptic.success()
            }
        }
        .sheet(isPresented: $showReminderSettings) {
            SupplementReminderSettingsView()
        }
        .alert(restockToast ?? "", isPresented: Binding(get: { restockToast != nil }, set: { if !$0 { restockToast = nil } })) {
            Button("OK") { restockToast = nil }
        }
        .onAppear {
            recomputeRules()
            guard !demoModalOpened, let modal = initialDemoModal else { return }
            demoModalOpened = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                if modal == "scan" {
                    scanDraft = IdentScannedDraft(
                        draft: ScannedSupplementDraft(
                            name: AppLang.isChinese ? "维生素 D3" : "Vitamin D3",
                            nutrients: [Nutrient(key: "vitD", amount: 2000, unit: "IU")],
                            perServing: "粒",
                            bottleCount: 120,
                            slot: .breakfast,
                            rawText: "Vitamin D3 2000 IU · 120 Softgels"
                        )
                    )
                } else if modal == "dose", let first = store.activeSupplements.first(where: { $0.nutrients.contains { $0.key == "vitD" } }) ?? store.activeSupplements.first {
                    editingDose = first
                } else if modal == "dietToast", let whey = store.activeSupplements.first(where: { $0.isLoggedToDiet }) {
                    dietSyncToast = MealEntry(
                        day: Day.today,
                        meal: whey.slot.mappedDietMeal,
                        name: whey.name,
                        grams: whey.estimatedDietGrams,
                        total: whey.nutrition ?? Nutrition(kcal: 120, protein: 24, fat: 1.5, carb: 3),
                        foodId: nil,
                        source: "supplement",
                        createdAt: Date(),
                        supplementId: whey.id,
                        unitLabel: whey.doseText
                    )
                }
            }
        }
        .onChange(of: store.supplements) { _, _ in
            recomputeRules()
        }
    }

    // MARK: - 顶部玻璃圆形返回 + 右上菜单与玻璃「＋」
    private var topBar: some View {
        HStack(spacing: 10) {
            GlassCircleButton(systemName: "chevron.left", size: 40, iconSize: 16) {
                dismiss()
            }
            .accessibilityLabel("Go Back")

            Spacer()

            Menu {
                Button {
                    showReminderSettings = true
                } label: {
                    Label(AppLang.isChinese ? "提醒时间设置" : String(localized: "Reminder Schedule"), systemImage: "bell")
                }

                Divider()

                // 按需求 0：右上角菜单留一个灰色「问二队长（即将上线）」
                Button {} label: {
                    Label(AppLang.isChinese ? "问二队长（即将上线）" : String(localized: "Ask Coach 2 (Coming Soon)"), systemImage: "person.wave.2")
                }
                .disabled(true)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 40)
                    .glassSurface(in: Circle(), interactive: true)
            }

            Menu {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        showCamera = true
                    } label: {
                        Label(AppLang.isChinese ? "拍照识别补剂瓶" : String(localized: "Scan Bottle with Camera"), systemImage: "camera")
                    }
                }
                Button {
                    showPhotoPicker = true
                } label: {
                    Label(AppLang.isChinese ? "从相册选图识别" : String(localized: "Recognize from Photo"), systemImage: "photo")
                }
                Button {
                    scanDraft = IdentScannedDraft(
                        draft: ScannedSupplementDraft(
                            name: "",
                            nutrients: [Nutrient(key: "vitD", amount: 1000, unit: "IU")],
                            perServing: "粒",
                            bottleCount: 60,
                            slot: .breakfast,
                            rawText: ""
                        )
                    )
                } label: {
                    Label(AppLang.isChinese ? "手动添加" : String(localized: "Add Manually"), systemImage: "square.and.pencil")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 40)
                    .glassSurface(in: Circle(), interactive: true)
            }
            .accessibilityLabel(AppLang.isChinese ? "添加补剂" : "Add Supplement")
        }
    }

    private var headerTitle: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(
                remainingTodayCount == 0
                    ? (AppLang.isChinese ? "今天 · 已全部吃完" : String(localized: "Today · All taken"))
                    : (AppLang.isChinese ? "今天 · 还差 \(remainingTodayCount) 种" : "Today · \(remainingTodayCount) left")
            )
            .font(.system(size: 13))
            .monospacedDigit()
            .foregroundStyle(.secondary)

            Text(AppLang.isChinese ? "补剂柜" : String(localized: "Supplements"))
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.primary)
        }
    }

    private var emptyCard: some View {
        GlassCard(cornerRadius: 28, padding: 24, alignment: .center) {
            VStack(spacing: 12) {
                Image(systemName: "pill")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(AppLang.isChinese ? "补剂柜还是空的" : String(localized: "No Supplements Yet"))
                    .font(.system(size: 17, weight: .semibold))
                Text(AppLang.isChinese ? "拍一下补剂瓶自动认出成分和含量，按时段提醒" : String(localized: "Scan a supplement bottle to recognize nutrients and schedule daily reminders"))
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                AccentCapsuleButton(
                    title: AppLang.isChinese ? "添加第一种补剂" : String(localized: "Add First Supplement"),
                    systemImage: "plus",
                    height: 50
                ) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        showCamera = true
                    } else {
                        scanDraft = IdentScannedDraft(
                            draft: ScannedSupplementDraft(
                                name: AppLang.isChinese ? "维生素 D3" : "Vitamin D3",
                                nutrients: [Nutrient(key: "vitD", amount: 1000, unit: "IU")],
                                perServing: "粒",
                                bottleCount: 90,
                                slot: .breakfast,
                                rawText: ""
                            )
                        )
                    }
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - 按时段分组（空的时段不显示；冲突与超限缓存至 @State，仅在补剂列表变动时重算）
    private var slotSections: some View {
        let conflicts = cachedConflicts
        let overLimits = cachedOverLimits

        return VStack(alignment: .leading, spacing: 18) {
            if !overLimits.isEmpty {
                GlassCard(cornerRadius: 22, padding: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(overLimits) { item in
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.circle")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Color(.systemRed))
                                Text(
                                    AppLang.isChinese
                                        ? "\(item.name) 每日合计 \(fmtNum(item.totalAmount)) \(item.unit)，超过上限 \(fmtNum(item.upperLimit ?? 0)) \(item.unit)"
                                        : "\(item.name) total \(fmtNum(item.totalAmount)) \(item.unit) exceeds UL \(fmtNum(item.upperLimit ?? 0)) \(item.unit)"
                                )
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color(.systemRed))
                            }
                        }
                    }
                }
            }

            ForEach(Supplement.Slot.allCases) { slot in
                let items = active.filter { $0.slot == slot }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(slot.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(store.supplementReminders.timeLabel(for: slot))
                                .font(.system(size: 13))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 4)

                        let slotConflicts = conflicts.filter { $0.slot == slot }
                        ForEach(slotConflicts) { c in
                            GlassCard(cornerRadius: 20, padding: 12) {
                                HStack(spacing: 10) {
                                    Image(systemName: "exclamationmark.triangle")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(Color(.systemYellow))
                                    Text(c.message)
                                        .font(.system(size: 13))
                                        .foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 6)
                                    Button {
                                        Haptic.success()
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                            store.moveSupplement(id: c.targetSupplementId, to: c.suggestedSlot)
                                        }
                                    } label: {
                                        Text(AppLang.isChinese ? "一键改时段" : String(localized: "Move"))
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(Theme.accent)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        GlassCard(cornerRadius: 28, padding: 16) {
                            VStack(spacing: 0) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                    if idx > 0 {
                                        GlassDivider().padding(.vertical, 12)
                                    }
                                    SupplementSwipeRow(
                                        onSkip: {
                                            Haptic.tap()
                                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                                store.setIntake(for: item.id, status: .skipped, on: Day.today)
                                            }
                                        },
                                        onEdit: { editingInfo = item },
                                        onDelete: {
                                            Haptic.tap()
                                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                                store.deleteSupplement(id: item.id)
                                            }
                                        }
                                    ) {
                                        supplementRow(item, slot: slot)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func supplementRow(_ item: Supplement, slot: Supplement.Slot) -> some View {
        let status = store.intakeStatus(for: item.id, on: Day.today)
        let overdue = isOverdue(slot: slot, status: status)
        let showDietBadge = FeatureFlags.diet && item.isLoggedToDiet

        return HStack(spacing: 12) {
            Button {
                Haptic.tap()
                editingDose = item
            } label: {
                HStack(spacing: 12) {
                    if showDietBadge {
                        FoodThumb(name: item.name, size: 40, cornerRadius: 12)
                            .equatable()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(item.name)
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(status == .skipped ? .secondary : .primary)
                                .lineLimit(1)
                            if showDietBadge {
                                Text(AppLang.isChinese ? "记入饮食" : "Logs to Diet")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.7)
                                    )
                            }
                        }
                        Text(showDietBadge ? item.dietRowSubtitle : item.rowSubtitle)
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if overdue {
                Text(AppLang.isChinese ? "漏吃" : String(localized: "Overdue"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(.systemRed))
            } else if status == .skipped {
                Text(AppLang.isChinese ? "跳过" : String(localized: "Skipped"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            Button {
                Haptic.tap(.medium)
                withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) {
                    if status == .taken {
                        store.setIntake(for: item.id, status: nil, on: Day.today)
                        if dietSyncToast?.supplementId == item.id {
                            dietToastTask?.cancel()
                            dietSyncToast = nil
                        }
                    } else {
                        if let synced = store.setIntake(for: item.id, status: .taken, on: Day.today), FeatureFlags.diet {
                            presentDietSyncToast(synced)
                        }
                    }
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(status == .taken ? Theme.accent : Color.clear)
                        .frame(width: 28, height: 28)
                        .overlay(
                            Circle().strokeBorder(
                                status == .taken ? Theme.accent : Color.primary.opacity(0.22),
                                lineWidth: 1.5
                            )
                        )
                    if status == .taken {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : .white)
                    } else if status == .skipped {
                        Image(systemName: "minus")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 32, height: 32)
                .contentShape(Circle())
            }
            .buttonStyle(PressScale())
            .accessibilityLabel(status == .taken ? "Taken" : "Mark Taken")
        }
        .contextMenu {
            Button {
                store.setIntake(for: item.id, status: .skipped, on: Day.today)
            } label: {
                Label(AppLang.isChinese ? "今天跳过" : String(localized: "Skip Today"), systemImage: "forward")
            }
            Button {
                editingInfo = item
            } label: {
                Label(String(localized: "Edit"), systemImage: "pencil")
            }
            Button(role: .destructive) {
                store.deleteSupplement(id: item.id)
            } label: {
                Label(String(localized: "Delete"), systemImage: "trash")
            }
        }
    }

    private func isOverdue(slot: Supplement.Slot, status: IntakeLog.Status?) -> Bool {
        guard status == nil, slot != .postWorkout, !DemoMode.active else { return false }
        guard let slotMins = store.supplementReminders.minutes(for: slot) else { return false }
        let comps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let nowMins = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        return nowMins >= slotMins + 60
    }

    // MARK: - 底部：本周按时率 + 快吃完了
    private var adherenceAndLowStockSection: some View {
        let rate = store.weeklySupplementAdherenceRate()
        let lowItems = active.filter(\.isRunningLow)

        return VStack(alignment: .leading, spacing: 14) {
            GlassCard(cornerRadius: 28, padding: 16) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(AppLang.isChinese ? "本周按时率" : String(localized: "Weekly On-Time Rate"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("\(Int((rate * 100).rounded()))%")
                            .font(.system(size: 30, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                    Spacer()
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.10))
                            Capsule()
                                .fill(Theme.accent)
                                .frame(width: max(8, geo.size.width * rate))
                        }
                    }
                    .frame(width: 120, height: 8)
                }
            }

            if !lowItems.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(AppLang.isChinese ? "快吃完了" : String(localized: "Running Low"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(spacing: 0) {
                            ForEach(Array(lowItems.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 {
                                    GlassDivider().padding(.vertical, 12)
                                }
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.name)
                                            .font(.system(size: 17, weight: .medium))
                                        if let rem = item.remaining, let days = item.remainingDays {
                                            Text(AppLang.isChinese ? "剩 \(rem) \(item.perServing)，约 \(days) 天" : "\(rem) left · ~\(days)d")
                                                .font(.system(size: 13))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Button {
                                        Haptic.success()
                                        SupplementNotifier.scheduleRestockReminder(for: item)
                                        restockToast = AppLang.isChinese ? "已设置「\(item.name)」补货提醒" : "Restock reminder set for \(item.name)"
                                    } label: {
                                        Text(AppLang.isChinese ? "提醒我买" : String(localized: "Remind Me"))
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(Theme.accent)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    private func presentDietSyncToast(_ entry: MealEntry) {
        dietToastTask?.cancel()
        dietSyncToast = entry
        dietToastTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if dietSyncToast?.id == entry.id {
                    dietSyncToast = nil
                }
            }
        }
    }

    private func dietSyncToastBar(_ entry: MealEntry) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let shortName: String = {
            if AppLang.isChinese && entry.name.contains("蛋白粉") { return "蛋白粉" }
            return entry.name
        }()
        let headline = AppLang.isChinese
            ? "\(shortName)已记进今天的\(entry.meal.title)"
            : "\(shortName) logged to today's \(entry.meal.title)"
        let subline: String = {
            var parts: [String] = []
            if entry.total.protein >= 1 {
                parts.append(AppLang.isChinese ? "蛋白 +\(fmtNum(entry.total.protein)) g" : "Protein +\(fmtNum(entry.total.protein)) g")
            } else if entry.total.fat >= 0.5 {
                parts.append(AppLang.isChinese ? "脂肪 +\(fmtNum(entry.total.fat)) g" : "Fat +\(fmtNum(entry.total.fat)) g")
            } else if entry.total.carb >= 1 {
                parts.append(AppLang.isChinese ? "碳水 +\(fmtNum(entry.total.carb)) g" : "Carbs +\(fmtNum(entry.total.carb)) g")
            }
            parts.append("\(Int(entry.total.kcal.rounded())) kcal")
            return parts.joined(separator: " · ")
        }()

        return HStack(spacing: 12) {
            FoodThumb(name: entry.name, size: 38, cornerRadius: 11)
                .equatable()
            VStack(alignment: .leading, spacing: 2) {
                Text(headline)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subline)
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                Haptic.tap()
                store.deleteMealEntry(id: entry.id)
                dietToastTask?.cancel()
                dietSyncToast = nil
            } label: {
                Text(AppLang.isChinese ? "撤销" : "Undo")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("supplementDietUndoButton")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .glassSurface(in: shape)
    }

    private var disclaimerFooter: some View {
        Text(AppLang.isChinese ? "仅供参考，不替代医生诊断" : String(localized: "For reference only; not a substitute for medical diagnosis"))
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 8)
    }
}

struct IdentScannedDraft: Identifiable {
    let id = UUID()
    let draft: ScannedSupplementDraft
}

// MARK: - 自定义左滑操作行（适配 ScrollView + GlassCard，避免使用 List/Form）
struct SupplementSwipeRow<Content: View>: View {
    let onSkip: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let content: Content

    init(
        onSkip: @escaping () -> Void,
        onEdit: @escaping () -> Void,
        onDelete: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.onSkip = onSkip
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.content = content()
    }

    @State private var offsetX: CGFloat = 0
    private let actionWidth: CGFloat = 186

    var body: some View {
        ZStack(alignment: .trailing) {
            if offsetX < -4 {
                HStack(spacing: 6) {
                    swipePill(title: AppLang.isChinese ? "跳过" : "Skip", color: Color(.systemGray)) {
                        close(); onSkip()
                    }
                    swipePill(title: AppLang.isChinese ? "编辑" : "Edit", color: Color(.systemGray2)) {
                        close(); onEdit()
                    }
                    swipePill(title: AppLang.isChinese ? "删除" : "Delete", color: Color(.systemRed)) {
                        close(); onDelete()
                    }
                }
                .transition(.opacity)
            }

            content
                .background(Color.clear)
                .offset(x: offsetX)
                .gesture(
                    DragGesture(minimumDistance: 16, coordinateSpace: .local)
                        .onChanged { v in
                            guard abs(v.translation.width) > abs(v.translation.height) else { return }
                            let target = v.translation.width < 0 ? max(-actionWidth, v.translation.width) : min(0, -actionWidth + v.translation.width)
                            offsetX = min(0, target)
                        }
                        .onEnded { v in
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                offsetX = v.translation.width < -50 ? -actionWidth : 0
                            }
                        }
                )
        }
    }

    private func close() {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { offsetX = 0 }
    }

    private func swipePill(title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 36)
                .background(Capsule().fill(color))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 2.3 拍照识别结果与手动编辑页
struct SupplementScanResultView: View {
    @Environment(\.dismiss) private var dismiss

    private let existingID: UUID?
    @State private var name: String
    @State private var nutrients: [Nutrient]
    @State private var perServing: String
    @State private var dose: Double
    @State private var bottleCountText: String
    @State private var slot: Supplement.Slot
    @State private var doseSource: Supplement.DoseSource
    @State private var logToDiet: Bool
    @State private var dietKcalText: String
    @State private var dietProteinText: String
    @State private var dietCarbText: String
    @State private var dietFatText: String
    @State private var userTouchedDietToggle: Bool
    let onSave: (Supplement) -> Void

    init(initial: ScannedSupplementDraft, onSave: @escaping (Supplement) -> Void) {
        self.existingID = nil
        _name = State(initialValue: initial.name)
        _nutrients = State(initialValue: initial.nutrients.isEmpty ? [Nutrient(key: "vitD", amount: 1000, unit: "IU")] : initial.nutrients)
        _perServing = State(initialValue: initial.perServing)
        _dose = State(initialValue: 1)
        _bottleCountText = State(initialValue: initial.bottleCount.map(String.init) ?? "60")
        _slot = State(initialValue: initial.slot)
        _doseSource = State(initialValue: .custom)
        let preset = Supplement.defaultNutritionPreset(for: initial.name)
        _logToDiet = State(initialValue: preset != nil)
        _dietKcalText = State(initialValue: preset.map { fmtNum($0.kcal) } ?? "")
        _dietProteinText = State(initialValue: preset.map { fmtNum($0.protein) } ?? "")
        _dietCarbText = State(initialValue: preset.map { fmtNum($0.carb) } ?? "")
        _dietFatText = State(initialValue: preset.map { fmtNum($0.fat) } ?? "")
        _userTouchedDietToggle = State(initialValue: false)
        self.onSave = onSave
    }

    init(editingExisting s: Supplement, onSave: @escaping (Supplement) -> Void) {
        self.existingID = s.id
        _name = State(initialValue: s.name)
        _nutrients = State(initialValue: s.nutrients.isEmpty ? [Nutrient(key: "vitD", amount: 1000, unit: "IU")] : s.nutrients)
        _perServing = State(initialValue: s.perServing)
        _dose = State(initialValue: s.dose)
        _bottleCountText = State(initialValue: s.remaining.map(String.init) ?? "")
        _slot = State(initialValue: s.slot)
        _doseSource = State(initialValue: s.doseSource)
        _logToDiet = State(initialValue: s.isLoggedToDiet)
        _dietKcalText = State(initialValue: s.nutrition.map { fmtNum($0.kcal) } ?? "")
        _dietProteinText = State(initialValue: s.nutrition.map { fmtNum($0.protein) } ?? "")
        _dietCarbText = State(initialValue: s.nutrition.map { fmtNum($0.carb) } ?? "")
        _dietFatText = State(initialValue: s.nutrition.map { fmtNum($0.fat) } ?? "")
        _userTouchedDietToggle = State(initialValue: true)
        self.onSave = onSave
    }

    private let units = ["IU", "mg", "μg", "g"]
    private let servingUnits = ["粒", "片", "勺", "g"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        GlassCapsuleButton(String(localized: "Cancel"), tint: .primary, weight: .medium) {
                            dismiss()
                        }
                        Spacer()
                    }

                    Text(existingID == nil
                         ? (AppLang.isChinese ? "识别结果确认" : String(localized: "Confirm Supplement"))
                         : (AppLang.isChinese ? "编辑补剂" : String(localized: "Edit Supplement")))
                        .font(.system(size: 30, weight: .bold))

                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(AppLang.isChinese ? "补剂名称" : String(localized: "Name"))
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                                TextField(AppLang.isChinese ? "例如：维生素 D3" : "e.g. Vitamin D3", text: $name)
                                    .font(.system(size: 17, weight: .medium))
                                    .onChange(of: name) { _, newName in
                                        guard FeatureFlags.diet, !userTouchedDietToggle else { return }
                                        if let preset = Supplement.defaultNutritionPreset(for: newName) {
                                            logToDiet = true
                                            dietKcalText = fmtNum(preset.kcal)
                                            dietProteinText = fmtNum(preset.protein)
                                            dietCarbText = fmtNum(preset.carb)
                                            dietFatText = fmtNum(preset.fat)
                                        }
                                    }
                            }

                            GlassDivider()

                            HStack {
                                Text(AppLang.isChinese ? "计量单位" : String(localized: "Unit per Dose"))
                                    .font(.system(size: 15))
                                Spacer()
                                Picker("", selection: $perServing) {
                                    ForEach(servingUnits, id: \.self) { u in
                                        Text(u).tag(u)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 180)
                            }

                            GlassDivider()

                            HStack {
                                Text(AppLang.isChinese ? "一瓶数量（可选）" : String(localized: "Count per Bottle"))
                                    .font(.system(size: 15))
                                Spacer()
                                TextField("60", text: $bottleCountText)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .font(.system(size: 17, weight: .semibold))
                                    .monospacedDigit()
                                    .frame(width: 80)
                                Text(perServing)
                                    .font(.system(size: 14))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    // 每粒含量表（支持复合维生素多成分）
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(AppLang.isChinese ? "每\(perServing)成分含量" : String(localized: "Nutrients per Serving"))
                                .font(.system(size: 15, weight: .semibold))
                            Spacer()
                            Button {
                                Haptic.tap()
                                nutrients.append(Nutrient(key: "vitC", amount: 100, unit: "mg"))
                            } label: {
                                Text(AppLang.isChinese ? "+ 添加成分" : "+ Add Nutrient")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Theme.accent)
                            }
                            .buttonStyle(.plain)
                        }

                        GlassCard(cornerRadius: 28, padding: 16) {
                            VStack(spacing: 12) {
                                ForEach(nutrients.indices, id: \.self) { idx in
                                    if idx > 0 { GlassDivider() }
                                    HStack(spacing: 8) {
                                        Picker("", selection: Binding(
                                            get: { nutrients[idx].key },
                                            set: { newKey in
                                                nutrients[idx].key = newKey
                                                if let meta = SupplementRules.shared.nutrientMeta(newKey) {
                                                    nutrients[idx].unit = meta.unit
                                                    if idx == 0 { slot = meta.slot }
                                                }
                                            }
                                        )) {
                                            ForEach(SupplementRules.shared.metas) { m in
                                                Text(m.displayName).tag(m.key)
                                            }
                                        }
                                        .tint(.primary)

                                        Spacer()

                                        TextField(
                                            "0",
                                            text: Binding(
                                                get: { fmtNum(nutrients[idx].amount) },
                                                set: { v in
                                                    if let d = Double(v.replacingOccurrences(of: ",", with: ".")) {
                                                        nutrients[idx].amount = d
                                                    }
                                                }
                                            )
                                        )
                                        .keyboardType(.decimalPad)
                                        .multilineTextAlignment(.trailing)
                                        .font(.system(size: 17, weight: .semibold))
                                        .monospacedDigit()
                                        .frame(width: 72)

                                        Picker("", selection: $nutrients[idx].unit) {
                                            ForEach(units, id: \.self) { Text($0).tag($0) }
                                        }
                                        .tint(.secondary)

                                        if nutrients.count > 1 {
                                            Button {
                                                nutrients.remove(at: idx)
                                            } label: {
                                                Image(systemName: "minus.circle.fill")
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if FeatureFlags.diet {
                        GlassCard(cornerRadius: 28, padding: 16) {
                            VStack(alignment: .leading, spacing: 12) {
                                Toggle(isOn: Binding(
                                    get: { logToDiet },
                                    set: { on in
                                        userTouchedDietToggle = true
                                        logToDiet = on
                                        if on && dietKcalText.isEmpty, let p = Supplement.defaultNutritionPreset(for: name) {
                                            dietKcalText = fmtNum(p.kcal)
                                            dietProteinText = fmtNum(p.protein)
                                            dietCarbText = fmtNum(p.carb)
                                            dietFatText = fmtNum(p.fat)
                                        }
                                    }
                                )) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(AppLang.isChinese ? "记入饮食" : "Log to Diet")
                                            .font(.system(size: 16, weight: .semibold))
                                        Text(AppLang.isChinese ? "打勾时把热量和营养同步进饮食" : "Auto-log calories & macros when checked off")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .tint(Theme.accent)

                                if logToDiet {
                                    GlassDivider()
                                    dietMacroInputRow(AppLang.isChinese ? "热量 (kcal)" : "Calories (kcal)", text: $dietKcalText)
                                    GlassDivider()
                                    dietMacroInputRow(AppLang.isChinese ? "蛋白质 (g)" : "Protein (g)", text: $dietProteinText)
                                    GlassDivider()
                                    dietMacroInputRow(AppLang.isChinese ? "碳水 (g)" : "Carbs (g)", text: $dietCarbText)
                                    GlassDivider()
                                    dietMacroInputRow(AppLang.isChinese ? "脂肪 (g)" : "Fat (g)", text: $dietFatText)
                                }
                            }
                        }
                    }

                    AccentCapsuleButton(
                        title: existingID == nil
                            ? (AppLang.isChinese ? "放进补剂柜" : String(localized: "Add to Cabinet"))
                            : String(localized: "Save"),
                        height: 56
                    ) {
                        let finalName: String = {
                            let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !t.isEmpty { return t }
                            if let first = nutrients.first, let meta = SupplementRules.shared.nutrientMeta(first.key) {
                                return meta.displayName
                            }
                            return AppLang.isChinese ? "补剂" : "Supplement"
                        }()
                        let rem = Int(bottleCountText.trimmingCharacters(in: .whitespaces))
                        let resolvedNutrition: Nutrition? = {
                            guard logToDiet else { return nil }
                            let k = max(0, DietNumberParse.parse(dietKcalText) ?? 0)
                            let p = max(0, DietNumberParse.parse(dietProteinText) ?? 0)
                            let c = max(0, DietNumberParse.parse(dietCarbText) ?? 0)
                            let f = max(0, DietNumberParse.parse(dietFatText) ?? 0)
                            guard k > 0 || p > 0 || c > 0 || f > 0 else { return nil }
                            return Nutrition(kcal: k.rounded(), protein: p, fat: f, carb: c)
                        }()
                        let model = Supplement(
                            id: existingID ?? UUID(),
                            name: finalName,
                            nutrients: nutrients,
                            perServing: perServing,
                            dose: dose,
                            slot: slot,
                            doseSource: doseSource,
                            remaining: rem,
                            active: true,
                            nutrition: resolvedNutrition
                        )
                        onSave(model)
                        dismiss()
                    }
                    .padding(.top, 4)

                    Text(AppLang.isChinese ? "仅供参考，不替代医生诊断" : String(localized: "For reference only; not a substitute for medical diagnosis"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .padding(16)
            }
            .background(PageBackground())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func dietMacroInputRow(_ label: String, text: Binding<String>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 15))
                .foregroundStyle(.primary)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .frame(width: 90)
        }
    }
}

// MARK: - 2.4 剂量设置页（按体检建议 | 自定义、同成分合计与上限进度条、时段选择、剩余天数）
struct SupplementDoseView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var draft: Supplement
    @State private var remainingText: String
    let onSave: (Supplement) -> Void

    init(supplement: Supplement, onSave: @escaping (Supplement) -> Void) {
        _draft = State(initialValue: supplement)
        _remainingText = State(initialValue: supplement.remaining.map(String.init) ?? "")
        self.onSave = onSave
    }

    private var latestIndicators: [String: Double] {
        store.latestLabIndicatorMap()
    }

    private var labRec: LabDoseRecommendation? {
        SupplementRules.shared.recommendDose(for: draft, latestIndicators: latestIndicators)
    }

    private var simulatedAllSupplements: [Supplement] {
        var list = store.supplements
        if let i = list.firstIndex(where: { $0.id == draft.id }) {
            list[i] = draft
        } else {
            list.append(draft)
        }
        return list
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        GlassCapsuleButton(String(localized: "Cancel"), tint: .primary, weight: .medium) {
                            dismiss()
                        }
                        Spacer()
                        GlassCapsuleButton(String(localized: "Done"), tint: Theme.accent, weight: .semibold) {
                            draft.remaining = Int(remainingText.trimmingCharacters(in: .whitespaces))
                            onSave(draft)
                            dismiss()
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(AppLang.isChinese ? "剂量与时段" : String(localized: "Dose & Timing"))
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Text(draft.name)
                            .font(.system(size: 30, weight: .bold))
                    }

                    // 分段控件：按体检建议 | 自定义
                    doseModeSection

                    // 同成分合计和上限进度条
                    nutrientTotalsSection

                    // 时段选择 + 默认原因
                    slotPickerSection

                    // 剩余粒数与预计天数
                    remainingSection

                    Text(AppLang.isChinese ? "剂量请遵医嘱 · 仅供参考，不替代医生诊断" : String(localized: "Follow your physician's dosing advice · Not medical diagnosis"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 4)
                }
                .padding(16)
            }
            .background(PageBackground())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var doseModeSection: some View {
        let hasLab = (labRec != nil)
        return GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 0) {
                    modeButton(
                        title: AppLang.isChinese ? "按体检建议" : String(localized: "From Lab Report"),
                        selected: draft.doseSource == .report && hasLab,
                        enabled: hasLab
                    ) {
                        guard let rec = labRec else { return }
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            draft.doseSource = .report
                            draft.dose = rec.recommendedServings
                        }
                    }

                    modeButton(
                        title: AppLang.isChinese ? "自定义" : String(localized: "Custom"),
                        selected: draft.doseSource == .custom || !hasLab,
                        enabled: true
                    ) {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            draft.doseSource = .custom
                        }
                    }
                }
                .padding(4)
                .background(Capsule().fill(Color.primary.opacity(0.06)))

                if !hasLab {
                    Text(AppLang.isChinese ? "上传体检报告后可用「按体检建议」" : String(localized: "Upload a health report to unlock lab-guided dosing"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                } else if draft.doseSource == .report, let rec = labRec {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(rec.summary)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary)
                        Text("\(rec.basis) · " + (AppLang.isChinese ? "剂量请遵医嘱" : "Consult your doctor"))
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }

                GlassDivider()

                // ± 调整每日粒数
                HStack {
                    Text(AppLang.isChinese ? "每日用量" : String(localized: "Daily Dose"))
                        .font(.system(size: 16, weight: .medium))
                    Spacer()
                    HStack(spacing: 14) {
                        GlassCircleButton(systemName: "minus", size: 38, iconSize: 15) {
                            Haptic.tap()
                            draft.doseSource = .custom
                            draft.dose = max(0.5, ((draft.dose - 0.5) * 2).rounded() / 2)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(fmtNum(draft.dose))
                                .font(.system(size: 28, weight: .semibold))
                                .monospacedDigit()
                            Text(draft.displayPerServing)
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                        }
                        .frame(minWidth: 70)
                        GlassCircleButton(systemName: "plus", size: 38, iconSize: 15) {
                            Haptic.tap()
                            draft.doseSource = .custom
                            draft.dose = min(20, ((draft.dose + 0.5) * 2).rounded() / 2)
                        }
                    }
                }
            }
        }
    }

    private func modeButton(title: String, selected: Bool, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            guard enabled else { return }
            Haptic.tap()
            action()
        } label: {
            Text(title)
                .font(.system(size: 14, weight: selected ? .semibold : .medium))
                .foregroundStyle(
                    !enabled
                        ? Color.secondary.opacity(0.5)
                        : (selected ? (Skin.current == .x ? Color(.systemBackground) : .white) : .primary)
                )
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background {
                    if selected {
                        Capsule().fill(Theme.accent)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private var nutrientTotalsSection: some View {
        let keys = Set(draft.nutrients.map(\.key))
        let summaries = SupplementRules.shared.nutrientTotals(for: simulatedAllSupplements).filter { keys.contains($0.key) }

        return GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text(AppLang.isChinese ? "所有补剂同成分合计" : String(localized: "Combined Daily Intake"))
                    .font(.system(size: 15, weight: .semibold))

                ForEach(summaries) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(item.name)
                                .font(.system(size: 15))
                            Spacer()
                            if let ul = item.upperLimit {
                                Text("\(fmtNum(item.totalAmount)) / \(fmtNum(ul)) \(item.unit)")
                                    .font(.system(size: 14, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(item.isOverLimit ? Color(.systemRed) : .primary)
                            } else {
                                Text("\(fmtNum(item.totalAmount)) \(item.unit) · " + (AppLang.isChinese ? "无固定上限" : "No UL"))
                                    .font(.system(size: 14))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if item.upperLimit != nil {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.10))
                                    Capsule()
                                        .fill(item.isOverLimit ? Color(.systemRed) : Theme.accent)
                                        .frame(width: min(geo.size.width, max(8, geo.size.width * min(item.ratio, 1.0))))
                                }
                            }
                            .frame(height: 8)
                        }

                        if item.isOverLimit {
                            Text(AppLang.isChinese ? "已超过成人每日可耐受最高摄入量（NIH ODS），请调低剂量" : "Exceeds adult Tolerable Upper Intake Level (NIH ODS)")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color(.systemRed))
                        }
                    }
                }
            }
        }
    }

    private var slotPickerSection: some View {
        let primaryMeta = draft.nutrients.first.flatMap { SupplementRules.shared.nutrientMeta($0.key) }
        return GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text(AppLang.isChinese ? "服用时段" : String(localized: "Time Slot"))
                    .font(.system(size: 15, weight: .semibold))

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(Supplement.Slot.allCases) { s in
                        let on = draft.slot == s
                        Button {
                            Haptic.tap()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                draft.slot = s
                            }
                        } label: {
                            Text(s.title)
                                .font(.system(size: 13, weight: on ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .foregroundStyle(on ? (Skin.current == .x ? Color(.systemBackground) : .white) : .primary)
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(on ? Theme.accent : Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let meta = primaryMeta {
                    let tip = AppLang.isChinese ? meta.tipZh : meta.tipEn
                    if !tip.isEmpty {
                        Text(tip)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var remainingSection: some View {
        let remInt = Int(remainingText.trimmingCharacters(in: .whitespaces))
        let days = SupplementRules.remainingDays(remaining: remInt, dailyDose: draft.dose)

        return GlassCard(cornerRadius: 28, padding: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppLang.isChinese ? "剩余存量" : String(localized: "Remaining Stock"))
                        .font(.system(size: 15, weight: .semibold))
                    if let remInt, let days {
                        Text(AppLang.isChinese ? "剩 \(remInt) \(draft.perServing)，约 \(days) 天" : "\(remInt) left · ~\(days) days")
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(days <= 7 ? Color(.systemRed) : .secondary)
                    }
                }
                Spacer()
                TextField("96", text: $remainingText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 24, weight: .semibold))
                    .monospacedDigit()
                    .frame(width: 84)
                Text(draft.displayPerServing)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - 2.5 补剂提醒时间设置面板
struct SupplementReminderSettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(spacing: 12) {
                            Toggle(AppLang.isChinese ? "开启补剂按时提醒" : String(localized: "Enable Supplement Reminders"),
                                   isOn: $store.supplementReminders.enabled)
                            GlassDivider()
                            Toggle(AppLang.isChinese ? "早上 7:30 今日总览（可选）" : String(localized: "7:30 AM Daily Overview"),
                                   isOn: $store.supplementReminders.morningOverview)
                        }
                    }

                    if store.supplementReminders.enabled {
                        GlassCard(cornerRadius: 28, padding: 16) {
                            VStack(spacing: 12) {
                                ForEach(Array(Supplement.Slot.allCases.filter { $0 != .postWorkout }.enumerated()), id: \.element.id) { idx, slot in
                                    if idx > 0 { GlassDivider() }
                                    HStack {
                                        Text(slot.title)
                                            .font(.system(size: 16))
                                        Spacer()
                                        DatePicker(
                                            "",
                                            selection: Binding(
                                                get: {
                                                    let mins = store.supplementReminders.minutes(for: slot) ?? 480
                                                    return Calendar.current.date(bySettingHour: mins / 60, minute: mins % 60, second: 0, of: Date()) ?? Date()
                                                },
                                                set: { d in
                                                    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                                                    store.supplementReminders.setTime(hour: c.hour ?? 8, minute: c.minute ?? 0, for: slot)
                                                }
                                            ),
                                            displayedComponents: .hourAndMinute
                                        )
                                        .labelsHidden()
                                    }
                                }
                                GlassDivider()
                                HStack {
                                    Text(Supplement.Slot.postWorkout.title)
                                        .font(.system(size: 16))
                                    Spacer()
                                    Text(AppLang.isChinese ? "每次保存/完成训练后立即提醒" : String(localized: "Right after logging a workout"))
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(PageBackground(showGlow: false))
            .navigationTitle(AppLang.isChinese ? "提醒时间" : String(localized: "Reminder Schedule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        SupplementNotifier.rescheduleAll(store: store)
                        dismiss()
                    }
                    .foregroundStyle(Theme.accent)
                }
            }
        }
    }
}

// MARK: - 相机拍照包装器（离线直接送给 Vision 识别，不上传、不存相册）
struct SupplementCameraSheet: UIViewControllerRepresentable {
    let onCapture: (UIImage?) -> Void

    func makeCoordinator() -> Coord { Coord(onCapture: onCapture) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coord: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onCapture: (UIImage?) -> Void
        init(onCapture: @escaping (UIImage?) -> Void) { self.onCapture = onCapture }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onCapture(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCapture(nil)
        }
    }
}
