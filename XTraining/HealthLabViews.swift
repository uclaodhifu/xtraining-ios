import SwiftUI
import Charts
import PhotosUI
import UniformTypeIdentifiers
import EventKit
import EventKitUI
import UIKit

// MARK: - 3.1 体检解读主入口（「我」→「体检」，分栏「解读 | 指标 | 复查」可左右滑）
struct HealthLabRootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var initialTab: Int = 0
    var initialModal: String? = nil     // "precheck" | "phenoage" | "plan" | "calendar"

    @State private var tab: Int = 0
    @State private var selectedReportId: UUID? = nil

    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var showPDFPicker = false
    @State private var verifyingDraft: IdentVerifyDraft? = nil

    @State private var showReportPicker = false
    @State private var showPreCheckup = false
    @State private var showPhenoAge = false
    @State private var showPlan = false
    @State private var showCalendar = false
    @State private var healthSnap = HealthKitSnapshot()
    @State private var demoOpened = false
    @Namespace private var segNS

    private var reports: [LabReport] { store.sortedLabReports }

    private var currentReport: LabReport? {
        if let id = selectedReportId, let found = reports.first(where: { $0.id == id }) {
            return found
        }
        return reports.first
    }

    private var previousReport: LabReport? {
        guard let cur = currentReport,
              let idx = reports.firstIndex(where: { $0.id == cur.id }),
              idx + 1 < reports.count else { return nil }
        return reports[idx + 1]
    }

    var body: some View {
        VStack(spacing: 0) {
            topHeader
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 10)

            if let report = currentReport {
                segmentedBar
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)

                TabView(selection: $tab) {
                    Group {
                        if tab == 0 {
                            HealthOverviewTab(
                                report: report,
                                previous: previousReport,
                                allReports: reports,
                                healthSnap: healthSnap,
                                onOpenPreCheckup: { showPreCheckup = true },
                                onOpenPhenoAge: { showPhenoAge = true },
                                onOpenPlan: { showPlan = true },
                                onOpenCalendar: { showCalendar = true }
                            )
                        } else {
                            Color.clear
                        }
                    }
                    .tag(0)

                    Group {
                        if tab == 1 {
                            HealthIndicatorsTab(report: report, allReports: reports)
                        } else {
                            Color.clear
                        }
                    }
                    .tag(1)

                    Group {
                        if tab == 2 {
                            HealthRecheckTab(report: report)
                        } else {
                            Color.clear
                        }
                    }
                    .tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            } else {
                emptyState
            }
        }
        .background(PageBackground())
        .toolbar(.hidden, for: .navigationBar)
        .fullSwipeBack(enabled: tab == 0)
        .trackPerfPage("体检解读")
        .onAppear {
            tab = initialTab
            if selectedReportId == nil { selectedReportId = reports.first?.id }
            if !demoOpened, let modal = initialModal {
                demoOpened = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    switch modal {
                    case "precheck": showPreCheckup = true
                    case "phenoage": showPhenoAge = true
                    case "plan": showPlan = true
                    case "calendar": showCalendar = true
                    default: break
                    }
                }
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let snap = await Health.shared.fetchHealthLabSnapshot()
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                healthSnap = snap
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $pickedPhotos, maxSelectionCount: 6, matching: .images)
        .onChange(of: pickedPhotos) { _, items in
            guard !items.isEmpty else { return }
            Task {
                var datas: [Data] = []
                for it in items {
                    if let d = try? await it.loadTransferable(type: Data.self) {
                        datas.append(d)
                    }
                }
                let cgs: [CGImage] = await Task.detached(priority: .userInitiated) {
                    datas.compactMap { FoodPhotoStore.decodeImage(from: $0, maxPixel: 2400)?.cgImage }
                }.value
                pickedPhotos = []
                if !cgs.isEmpty {
                    let parsed = await LabReportParser.recognizeImages(cgs, sex: store.preCheckupProfile.sex)
                    verifyingDraft = IdentVerifyDraft(items: parsed)
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            SupplementCameraSheet { img in
                showCamera = false
                guard let cg = img?.cgImage else { return }
                Task {
                    let parsed = await LabReportParser.recognizeImages([cg], sex: store.preCheckupProfile.sex)
                    verifyingDraft = IdentVerifyDraft(items: parsed)
                }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showPDFPicker) {
            PDFDocPicker { url in
                showPDFPicker = false
                guard let url else { return }
                Task {
                    let parsed = await LabReportParser.recognizePDF(url: url, sex: store.preCheckupProfile.sex)
                    verifyingDraft = IdentVerifyDraft(items: parsed)
                }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $verifyingDraft) { draft in
            LabVerificationSheet(initialItems: draft.items) { savedReport in
                store.upsertLabReport(savedReport)
                selectedReportId = savedReport.id
                Haptic.success()
            }
        }
        .sheet(isPresented: $showReportPicker) {
            LabReportListSheet(selectedId: $selectedReportId)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showPreCheckup) {
            PreCheckupView()
        }
        .sheet(isPresented: $showPhenoAge) {
            if let r = currentReport {
                PhenoAgeView(report: r, previous: previousReport)
            }
        }
        .sheet(isPresented: $showPlan) {
            if let r = currentReport {
                ImprovementPlanView(report: r, healthSnap: healthSnap)
            }
        }
        .sheet(isPresented: $showCalendar) {
            ScreeningCalendarView(latestReport: currentReport)
        }
    }

    // MARK: - 顶部栏与多份报告切换
    private var topHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                GlassCircleButton(systemName: "chevron.left", size: 40, iconSize: 16) {
                    dismiss()
                }
                .accessibilityLabel("Go Back")

                Spacer()

                GlassCircleButton(systemName: "checklist", size: 40, iconSize: 16) {
                    showPreCheckup = true
                }
                .accessibilityLabel(AppLang.isChinese ? "体检前清单" : "Pre-Checkup List")

                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showCamera = true } label: {
                            Label(AppLang.isChinese ? "拍照识别化验单" : String(localized: "Scan with Camera"), systemImage: "camera")
                        }
                    }
                    Button { showPhotoPicker = true } label: {
                        Label(AppLang.isChinese ? "从相册选择（可多张）" : String(localized: "Choose from Photos"), systemImage: "photo.on.rectangle")
                    }
                    Button { showPDFPicker = true } label: {
                        Label(AppLang.isChinese ? "导入 PDF 体检报告" : String(localized: "Import PDF Report"), systemImage: "doc.richtext")
                    }
                    Divider()
                    Button {
                        verifyingDraft = IdentVerifyDraft(items: [])
                    } label: {
                        Label(AppLang.isChinese ? "手动录入指标" : String(localized: "Enter Manually"), systemImage: "square.and.pencil")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .glassSurface(in: Circle(), interactive: true)
                }
                .accessibilityLabel(AppLang.isChinese ? "添加体检报告" : "Add Lab Report")
            }

            VStack(alignment: .leading, spacing: 4) {
                if let r = currentReport {
                    Button {
                        Haptic.tap()
                        showReportPicker = true
                    } label: {
                        HStack(spacing: 4) {
                            Text(
                                AppLang.isChinese
                                    ? "\(r.date) · \(r.institution) · 共 \(reports.count) 份报告"
                                    : "\(r.date) · \(r.institution) · \(reports.count) reports"
                            )
                            .font(.system(size: 13))
                            .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Text(AppLang.isChinese ? "体检" : String(localized: "Health Checkup"))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.primary)
            }
        }
    }

    private var segmentedBar: some View {
        let tabs: [(Int, String)] = [
            (0, AppLang.isChinese ? "解读" : String(localized: "Overview")),
            (1, AppLang.isChinese ? "指标" : String(localized: "Biomarkers")),
            (2, AppLang.isChinese ? "复查" : String(localized: "Follow-Up")),
        ]
        return HStack(spacing: 0) {
            ForEach(tabs, id: \.0) { idx, title in
                let active = (tab == idx)
                Button {
                    Haptic.tap()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) { tab = idx }
                } label: {
                    Text(title)
                        .font(.system(size: 15, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? (Skin.current == .x ? Color(.systemBackground) : .white) : .secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background {
                            if active {
                                Capsule()
                                    .fill(Theme.accent)
                                    .matchedGeometryEffect(id: "healthTabSeg", in: segNS)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .glassSurface(in: Capsule())
    }

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 16) {
                GlassCard(cornerRadius: 28, padding: 24, alignment: .center) {
                    VStack(spacing: 12) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 32, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(AppLang.isChinese ? "还没有体检报告" : String(localized: "No Health Reports Yet"))
                            .font(.system(size: 17, weight: .semibold))
                        Text(AppLang.isChinese ? "拍照、选图或导入 PDF，全部在本机离线识别，结合你的训练记录解读" : String(localized: "Scan photos or PDF completely offline on your device, cross-referenced with your training logs"))
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        HStack(spacing: 10) {
                            AccentCapsuleButton(
                                title: AppLang.isChinese ? "导入报告" : String(localized: "Import Report"),
                                systemImage: "plus",
                                height: 50
                            ) {
                                showPhotoPicker = true
                            }
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                }

                // 没报告也能先看「体检前清单」与「体检日历」
                GlassCard(cornerRadius: 28, padding: 16) {
                    VStack(spacing: 0) {
                        Button { showPreCheckup = true } label: {
                            HStack {
                                Label(AppLang.isChinese ? "体检前清单（去医院前该加查什么、停什么）" : String(localized: "Pre-Checkup Checklist"), systemImage: "checklist")
                                    .font(.system(size: 16, weight: .medium))
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(.tertiary)
                            }
                            .foregroundStyle(.primary)
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)

                        GlassDivider().padding(.vertical, 12)

                        Button { showCalendar = true } label: {
                            HStack {
                                Label(AppLang.isChinese ? "体检筛查日历" : String(localized: "Screening Calendar"), systemImage: "calendar")
                                    .font(.system(size: 16, weight: .medium))
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(.tertiary)
                            }
                            .foregroundStyle(.primary)
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HealthFooterView()
            }
            .padding(16)
        }
    }
}

struct IdentVerifyDraft: Identifiable {
    let id = UUID()
    let items: [LabIndicatorResult]
}

struct HealthFooterView: View {
    var body: some View {
        VStack(spacing: 4) {
            Text(HealthKB.shared.footerText)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Text(AppLang.isChinese ? "仅供参考，不替代医生诊断" : String(localized: "For reference only; not a substitute for medical diagnosis"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 8)
    }
}

// MARK: - 3.3 第 1 栏：解读页（总览环 + 6 身体系统小格 + 和上次比 + 训练怎么调 + 延伸工具入口）
struct HealthOverviewTab: View {
    @EnvironmentObject var store: Store
    let report: LabReport
    let previous: LabReport?
    let allReports: [LabReport]
    let healthSnap: HealthKitSnapshot
    let onOpenPreCheckup: () -> Void
    let onOpenPhenoAge: () -> Void
    let onOpenPlan: () -> Void
    let onOpenCalendar: () -> Void

    private var sixSystems: [BodySystem] {
        // 默认展示核心 6 系统，若甲状腺也有数据则一并展示
        let base: [BodySystem] = [.liver, .kidney, .metabolic, .glucose, .blood, .nutrition]
        if report.items.contains(where: { $0.system == .thyroid }) {
            return base + [.thyroid]
        }
        return base
    }

    var body: some View {
        let total = max(1, report.items.count)
        let normal = report.normalCount
        let progress = Double(normal) / Double(total)
        let advices = HealthTrainingAdvisor.generate(
            report: report,
            workouts: store.workouts,
            supplements: store.supplements,
            weights: store.weights,
            healthSnap: healthSnap
        )
        let planFeedback: [String] = {
            guard let plan = store.improvementPlan, plan.sourceReportId != report.id else { return [] }
            return HealthPlanner.evaluatePlanProgress(plan: plan, newerReport: report)
        }()

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // 1. 总览环 + 一句总结 + 身体系统小格
                GlassCard(cornerRadius: 28, padding: 18) {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 18) {
                            ZStack {
                                Circle()
                                    .stroke(Color.primary.opacity(0.10), lineWidth: 9)
                                Circle()
                                    .trim(from: 0, to: progress)
                                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                VStack(spacing: 1) {
                                    Text(verbatim: "\(normal)/\(report.items.count)")
                                        .font(.system(size: 20, weight: .semibold))
                                        .monospacedDigit()
                                    Text(AppLang.isChinese ? "正常" : "Normal")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(width: 84, height: 84)

                            VStack(alignment: .leading, spacing: 6) {
                                Text(
                                    report.abnormalItems.isEmpty
                                        ? (AppLang.isChinese ? "整体状态良好" : "Looking Good")
                                        : (AppLang.isChinese ? "需要关注 \(report.abnormalItems.count) 项" : "\(report.abnormalItems.count) Markers Need Attention")
                                )
                                .font(.system(size: 20, weight: .bold))
                                Text(HealthTrainingAdvisor.oneLineSummary(for: report))
                                    .font(.system(size: 14))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        GlassDivider()

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(sixSystems) { sys in
                                let sysItems = report.items.filter { $0.system == sys }
                                let abnCount = sysItems.filter { $0.status != .normal }.count
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(abnCount > 0 ? Color(.systemRed) : Color(.systemGreen))
                                        .frame(width: 7, height: 7)
                                    Text(sys.title)
                                        .font(.system(size: 14, weight: .medium))
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                    Text(abnCount > 0 ? "\(abnCount)" : (AppLang.isChinese ? "正常" : "OK"))
                                        .font(.system(size: 13, weight: abnCount > 0 ? .semibold : .regular))
                                        .monospacedDigit()
                                        .foregroundStyle(abnCount > 0 ? Color(.systemRed) : .secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Color.primary.opacity(0.05))
                                )
                            }
                        }
                    }
                }

                // 改善计划达成反馈（新报告进来后对比）
                if !planFeedback.isEmpty {
                    GlassCard(cornerRadius: 24, padding: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(planFeedback, id: \.self) { msg in
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.circle")
                                        .foregroundStyle(Color(.systemGreen))
                                    Text(msg)
                                        .font(.system(size: 15, weight: .medium))
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                }

                // 2. 和上次比（变化最大的 3 项）
                if let prev = previous {
                    let changes = topThreeChanges(current: report, previous: prev)
                    if !changes.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeaderRow(title: AppLang.isChinese ? "和上次比" : String(localized: "Compared to Last"))
                            GlassCard(cornerRadius: 28, padding: 16) {
                                VStack(spacing: 0) {
                                    ForEach(Array(changes.enumerated()), id: \.element.id) { idx, c in
                                        if idx > 0 { GlassDivider().padding(.vertical, 12) }
                                        HStack {
                                            Text(c.name)
                                                .font(.system(size: 17, weight: .medium))
                                            Spacer()
                                            Text(verbatim: "\(fmtNum(c.prevVal)) → \(fmtNum(c.curVal)) \(c.unit)")
                                                .font(.system(size: 15, weight: .semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(c.color)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 3. 训练怎么调（结合训练记录、补剂柜、Apple 健康）
                if !advices.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderRow(title: AppLang.isChinese ? "训练怎么调" : String(localized: "Training Adjustments"))
                        GlassCard(cornerRadius: 28, padding: 16) {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(advices.enumerated()), id: \.element.id) { idx, adv in
                                    if idx > 0 { GlassDivider().padding(.vertical, 12) }
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(adv.title)
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(.primary)
                                        Text(adv.detail)
                                            .font(.system(size: 14))
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                    }
                }

                // 4. 四大健康工具卡：血液年龄、8 周改善计划、体检前清单、体检日历
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeaderRow(title: AppLang.isChinese ? "深度工具" : String(localized: "Health Tools"))
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        let pheno = PhenoAgeCalculator.evaluate(report: report)
                        toolTile(
                            icon: "drop",
                            title: AppLang.isChinese ? "血液年龄" : "Blood Age",
                            big: pheno.phenoAge.map { fmtNum($0) } ?? "—",
                            unit: pheno.phenoAge != nil ? (AppLang.isChinese ? "岁" : "yr") : "",
                            sub: pheno.phenoAge != nil
                                ? (AppLang.isChinese ? "实际 \(report.age) 岁" : "Chronological \(report.age)")
                                : (AppLang.isChinese ? "还差 \(pheno.missingNames.first ?? "hs-CRP")" : "Missing \(pheno.missingNames.first ?? "hs-CRP")"),
                            action: onOpenPhenoAge
                        )

                        toolTile(
                            icon: "target",
                            title: AppLang.isChinese ? "8 周改善计划" : "8-Week Plan",
                            big: "\(max(1, report.abnormalItems.count))",
                            unit: AppLang.isChinese ? "项" : "goals",
                            sub: store.improvementPlan != nil
                                ? (AppLang.isChinese ? "进行中 · 点此打卡" : "Active · Tap to check in")
                                : (AppLang.isChinese ? "从异常项一键生成" : "Generate from report"),
                            action: onOpenPlan
                        )

                        toolTile(
                            icon: "checklist",
                            title: AppLang.isChinese ? "体检前清单" : "Pre-Checkup",
                            big: AppLang.isChinese ? "加查" : "Prep",
                            unit: "",
                            sub: AppLang.isChinese ? "必查项与抽血前停练安排" : "Add-on tests & pre-draw pauses",
                            action: onOpenPreCheckup
                        )

                        toolTile(
                            icon: "calendar",
                            title: AppLang.isChinese ? "体检日历" : "Calendar",
                            big: AppLang.isChinese ? "排期" : "Plan",
                            unit: "",
                            sub: AppLang.isChinese ? "年度体检与年龄筛查" : "Annual & age-based screenings",
                            action: onOpenCalendar
                        )
                    }
                }

                HealthFooterView()
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }

    private func toolTile(icon: String, title: String, big: String, unit: String, sub: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            Tile(title: title, icon: icon) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(big)
                        .font(.system(size: 28, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(sub)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(PressScale())
    }

    private struct ChangeRow: Identifiable {
        var id: String { name }
        let name: String
        let prevVal: Double
        let curVal: Double
        let unit: String
        let pct: Double
        let color: Color
    }

    private func topThreeChanges(current: LabReport, previous: LabReport) -> [ChangeRow] {
        let prevMap = Dictionary(uniqueKeysWithValues: previous.items.map { ($0.indicatorId, $0) })
        var list: [ChangeRow] = []
        for cur in current.items {
            guard let old = prevMap[cur.indicatorId], old.value > 0 else { continue }
            let pct = abs(cur.value - old.value) / old.value
            guard pct >= 0.05 else { continue }
            let color: Color = cur.status == .normal
                ? (old.status != .normal ? Color(.systemGreen) : .primary)
                : Color(.systemRed)
            list.append(ChangeRow(name: cur.name, prevVal: old.value, curVal: cur.value, unit: cur.unit, pct: pct, color: color))
        }
        return Array(list.sorted { $0.pct > $1.pct }.prefix(3))
    }
}

// MARK: - 3.4 第 2 栏：指标页（需要关注 N 项 + 近 3 次趋势小折线 Swift Charts + 展开「这是什么 / 怎么办」+ 全部项）
struct HealthIndicatorsTab: View {
    let report: LabReport
    let allReports: [LabReport]
    @State private var expandedIds: Set<String> = []

    private var chronologicalRecent3: [LabReport] {
        Array(allReports.sorted { $0.date < $1.date }.suffix(3))
    }

    var body: some View {
        let abn = report.abnormalItems
        let normals = report.items.filter { $0.status == .normal }

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !abn.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(
                            AppLang.isChinese
                                ? "需要关注 \(abn.count) 项 · 近 \(min(3, allReports.count)) 次"
                                : "\(abn.count) Need Attention · Last \(min(3, allReports.count))"
                        )
                        .font(.system(size: 20, weight: .bold))

                        GlassCard(cornerRadius: 28, padding: 16) {
                            VStack(spacing: 0) {
                                ForEach(Array(abn.enumerated()), id: \.element.id) { idx, item in
                                    if idx > 0 { GlassDivider().padding(.vertical, 14) }
                                    indicatorRow(item)
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(
                        AppLang.isChinese
                            ? "全部 \(report.items.count) 项"
                            : "All \(report.items.count) Biomarkers"
                    )
                    .font(.system(size: 20, weight: .bold))

                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(spacing: 0) {
                            let allOrdered = abn + normals
                            ForEach(Array(allOrdered.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 { GlassDivider().padding(.vertical, 14) }
                                indicatorRow(item)
                            }
                        }
                    }
                }

                HealthFooterView()
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }

    private func historyPoints(for indicatorId: String) -> [(date: String, val: Double)] {
        chronologicalRecent3.compactMap { r in
            r.items.first(where: { $0.indicatorId == indicatorId }).map { (r.date, $0.value) }
        }
    }

    private func indicatorRow(_ item: LabIndicatorResult) -> some View {
        let meta = HealthKB.shared.byId[item.indicatorId]
        let isOpen = expandedIds.contains(item.indicatorId)
        let pts = historyPoints(for: item.indicatorId)
        let refText: String = {
            if let lo = item.printedLow, let hi = item.printedHigh {
                return "\(fmtNum(lo))–\(fmtNum(hi)) \(item.unit)"
            }
            if let meta {
                let g = meta.guidelineRange(sex: report.sex)
                return "\(fmtNum(g.low))–\(fmtNum(g.high)) \(item.unit)"
            }
            return ""
        }()
        let sourceTitle = meta?.sources.first?.displayName ?? (AppLang.isChinese ? "报告印制参考范围" : "Report Reference Range")

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                Haptic.tap()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    if isOpen { expandedIds.remove(item.indicatorId) }
                    else { expandedIds.insert(item.indicatorId) }
                }
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(item.name)
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(.primary)
                            if item.status != .normal {
                                Text(item.status.title)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(item.status.textColor)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                            }
                        }

                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(fmtNum(item.value))
                                .font(.system(size: 26, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                            Text(item.unit)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }

                        if !refText.isEmpty {
                            Text((AppLang.isChinese ? "参考 " : "Ref ") + refText + " · " + sourceTitle)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 8)

                    if pts.count >= 2 {
                        let vals = pts.map(\.val)
                        let lo = (vals.min() ?? 0) * 0.9
                        let hi = max(lo + 0.1, (vals.max() ?? 1) * 1.1)
                        Chart {
                            ForEach(Array(pts.enumerated()), id: \.offset) { idx, p in
                                LineMark(x: .value("i", idx), y: .value("v", p.val))
                                    .interpolationMethod(.catmullRom)
                                    .foregroundStyle(item.status == .normal ? Color.secondary : Theme.accent)
                                PointMark(x: .value("i", idx), y: .value("v", p.val))
                                    .foregroundStyle(item.status == .normal ? Color.secondary : Theme.accent)
                                    .symbolSize(22)
                            }
                        }
                        .chartYScale(domain: lo...hi)
                        .chartXAxis(.hidden)
                        .chartYAxis(.hidden)
                        .frame(width: 72, height: 38)
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                VStack(alignment: .leading, spacing: 8) {
                    if let diff = item.rangeDiffNote {
                        Text(diff)
                            .font(.system(size: 13))
                            .foregroundStyle(Color(.systemOrange))
                    }
                    if let meta {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(AppLang.isChinese ? "这是什么" : "What It Means")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text(AppLang.isChinese ? meta.whatZh : meta.whatEn)
                                .font(.system(size: 14))
                                .foregroundStyle(.primary)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(AppLang.isChinese ? "怎么办" : "Next Steps")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text(AppLang.isChinese ? meta.actionZh : meta.actionEn)
                                .font(.system(size: 14))
                                .foregroundStyle(.primary)
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
    }
}

// MARK: - 3.5 第 3 栏：复查页（按 KB 规则生成复查清单 + EventKit 加到日历）
struct HealthRecheckTab: View {
    let report: LabReport
    @State private var calDraft: HealthCalendarEventDraft? = nil

    var body: some View {
        let items = HealthPlanner.buildRecheckList(for: report)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if items.isEmpty {
                    GlassCard(cornerRadius: 28, padding: 24, alignment: .center) {
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 28))
                                .foregroundStyle(Color(.systemGreen))
                            Text(AppLang.isChinese ? "本次报告无需专项复查" : "No Urgent Follow-Ups")
                                .font(.system(size: 17, weight: .semibold))
                            Text(AppLang.isChinese ? "按年度体检节奏定期复核即可" : "Continue routine annual health screenings")
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { idx, it in
                                if idx > 0 { GlassDivider().padding(.vertical, 14) }
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(it.name)
                                            .font(.system(size: 17, weight: .semibold))
                                        Text(it.priorityTitle)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(it.priority == "mandatory" ? Theme.accent : .secondary)
                                        Spacer()
                                        Text(it.recheckDate)
                                            .font(.system(size: 13))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(it.reason)
                                        .font(.system(size: 14))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Button {
                                        Haptic.tap()
                                        calDraft = HealthCalendarEventDraft(
                                            title: AppLang.isChinese ? "复查：\(it.name)" : "Recheck: \(it.name)",
                                            date: Day.date(it.recheckDate),
                                            notes: it.reason + "\n" + (AppLang.isChinese ? "提示：抽血前停大重量训练 3 天、空腹前往。" : "Pause heavy training 3 days prior and fast overnight.")
                                        )
                                    } label: {
                                        Label(AppLang.isChinese ? "加到日历" : String(localized: "Add to Calendar"), systemImage: "calendar.badge.plus")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(Theme.accent)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                HealthFooterView()
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .sheet(item: $calDraft) { d in
            HealthEventEditSheet(draft: d)
        }
    }
}

// MARK: - 3.2.2 数值核对表（识别结果先给用户确认/可改，确认后才分析）
struct LabVerificationSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var date: Date = Day.nowDate
    @State private var institution: String = ""
    @State private var sex: String = "male"
    @State private var ageText: String = "30"
    @State private var rows: [EditableRow]
    let onConfirm: (LabReport) -> Void

    struct EditableRow: Identifiable {
        let id = UUID()
        var indicatorId: String
        var name: String
        var valueText: String
        var unit: String
        var lowText: String
        var highText: String
    }

    init(initialItems: [LabIndicatorResult], onConfirm: @escaping (LabReport) -> Void) {
        self.onConfirm = onConfirm
        let mapped: [EditableRow] = initialItems.map {
            EditableRow(
                indicatorId: $0.indicatorId,
                name: $0.name,
                valueText: fmtNum($0.rawValue),
                unit: $0.rawUnit,
                lowText: $0.printedLow.map(fmtNum) ?? "",
                highText: $0.printedHigh.map(fmtNum) ?? ""
            )
        }
        if mapped.isEmpty {
            _rows = State(initialValue: [
                EditableRow(indicatorId: "alt", name: "谷丙转氨酶", valueText: "42", unit: "U/L", lowText: "9", highText: "50"),
                EditableRow(indicatorId: "vit_d", name: "25-羟基维生素 D", valueText: "18.5", unit: "ng/mL", lowText: "30", highText: "100"),
            ])
        } else {
            _rows = State(initialValue: mapped)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        GlassCapsuleButton(String(localized: "Cancel"), tint: .primary, weight: .medium) { dismiss() }
                        Spacer()
                        GlassCapsuleButton(
                            AppLang.isChinese ? "确认分析" : String(localized: "Analyze"),
                            tint: Theme.accent,
                            weight: .semibold
                        ) {
                            commitReport()
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(AppLang.isChinese ? "请核对识别数值，可点击修改" : "Verify recognized values before analysis")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Text(AppLang.isChinese ? "数值核对表" : String(localized: "Verify Lab Values"))
                            .font(.system(size: 30, weight: .bold))
                    }

                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(spacing: 12) {
                            DatePicker(AppLang.isChinese ? "体检日期" : "Report Date", selection: $date, displayedComponents: .date)
                            GlassDivider()
                            HStack {
                                Text(AppLang.isChinese ? "体检机构" : "Institution")
                                Spacer()
                                TextField(AppLang.isChinese ? "如：爱康国宾 / 医院" : "Clinic / Lab", text: $institution)
                                    .multilineTextAlignment(.trailing)
                            }
                            GlassDivider()
                            HStack {
                                Text(AppLang.isChinese ? "性别与年龄" : "Sex & Age")
                                Spacer()
                                Picker("", selection: $sex) {
                                    Text(AppLang.isChinese ? "男" : "Male").tag("male")
                                    Text(AppLang.isChinese ? "女" : "Female").tag("female")
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 110)
                                TextField("30", text: $ageText)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .monospacedDigit()
                                    .frame(width: 48)
                                Text(AppLang.isChinese ? "岁" : "yr").foregroundStyle(.secondary)
                            }
                        }
                        .font(.system(size: 15))
                    }

                    HStack {
                        Text(AppLang.isChinese ? "项目与数值（\(rows.count) 项）" : "Biomarkers (\(rows.count))")
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Menu {
                            ForEach(HealthKB.shared.indicators) { meta in
                                Button(meta.displayName) {
                                    let g = meta.guidelineRange(sex: sex)
                                    rows.append(
                                        EditableRow(
                                            indicatorId: meta.id,
                                            name: meta.displayName,
                                            valueText: fmtNum(g.low),
                                            unit: meta.unit,
                                            lowText: fmtNum(g.low),
                                            highText: fmtNum(g.high)
                                        )
                                    )
                                }
                            }
                        } label: {
                            Text(AppLang.isChinese ? "+ 添加项目" : "+ Add Item")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.accent)
                        }
                    }

                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(spacing: 12) {
                            ForEach(rows.indices, id: \.self) { idx in
                                if idx > 0 { GlassDivider() }
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        TextField(AppLang.isChinese ? "项目名称" : "Marker", text: $rows[idx].name)
                                            .font(.system(size: 16, weight: .medium))
                                        Spacer()
                                        TextField("0", text: $rows[idx].valueText)
                                            .keyboardType(.decimalPad)
                                            .multilineTextAlignment(.trailing)
                                            .font(.system(size: 20, weight: .semibold))
                                            .monospacedDigit()
                                            .frame(width: 80)
                                        TextField("U/L", text: $rows[idx].unit)
                                            .font(.system(size: 13))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 56)
                                        Button {
                                            rows.remove(at: idx)
                                        } label: {
                                            Image(systemName: "minus.circle.fill")
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    HStack(spacing: 6) {
                                        Text(AppLang.isChinese ? "报告参考范围" : "Ref Range")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                        TextField(AppLang.isChinese ? "下限" : "Low", text: $rows[idx].lowText)
                                            .keyboardType(.decimalPad)
                                            .font(.system(size: 12))
                                            .monospacedDigit()
                                            .frame(width: 52)
                                        Text(verbatim: "–").font(.system(size: 12)).foregroundStyle(.secondary)
                                        TextField(AppLang.isChinese ? "上限" : "High", text: $rows[idx].highText)
                                            .keyboardType(.decimalPad)
                                            .font(.system(size: 12))
                                            .monospacedDigit()
                                            .frame(width: 52)
                                    }
                                }
                            }
                        }
                    }

                    HealthFooterView()
                }
                .padding(16)
            }
            .background(PageBackground())
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                sex = store.preCheckupProfile.sex
                ageText = "\(store.preCheckupProfile.age)"
            }
        }
        .toggleStyle(GreenSwitch())
    }

    private func commitReport() {
        let ageVal = max(12, min(110, Int(ageText) ?? 30))
        let inst = institution.trimmingCharacters(in: .whitespaces).ifEmpty(AppLang.isChinese ? "体检中心" : "Health Clinic")
        var evaluated: [LabIndicatorResult] = []
        for r in rows {
            guard let v = Double(r.valueText.replacingOccurrences(of: ",", with: ".")) else { continue }
            let lo = Double(r.lowText.replacingOccurrences(of: ",", with: "."))
            let hi = Double(r.highText.replacingOccurrences(of: ",", with: "."))
            if let item = LabReportParser.evaluateItem(
                rawName: r.name,
                rawValue: v,
                rawUnit: r.unit,
                printedLowRaw: lo,
                printedHighRaw: hi,
                printedFlag: nil,
                sex: sex
            ) {
                evaluated.append(item)
            }
        }
        store.preCheckupProfile.sex = sex
        store.preCheckupProfile.age = ageVal
        let report = LabReport(
            date: Day.str(date),
            institution: inst,
            sex: sex,
            age: ageVal,
            items: evaluated
        )
        onConfirm(report)
        dismiss()
    }
}

// MARK: - 多份报告切换列表
struct LabReportListSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedId: UUID?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(spacing: 0) {
                            ForEach(Array(store.sortedLabReports.enumerated()), id: \.element.id) { idx, r in
                                if idx > 0 { GlassDivider().padding(.vertical, 12) }
                                HStack {
                                    Button {
                                        selectedId = r.id
                                        dismiss()
                                    } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(verbatim: "\(r.date) · \(r.institution)")
                                                .font(.system(size: 17, weight: .medium))
                                                .foregroundStyle(.primary)
                                            Text(AppLang.isChinese ? "\(r.normalCount)/\(r.items.count) 正常" : "\(r.normalCount)/\(r.items.count) normal")
                                                .font(.system(size: 13))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)

                                    if selectedId == r.id || (selectedId == nil && idx == 0) {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(Theme.accent)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(PageBackground(showGlow: false))
            .navigationTitle(AppLang.isChinese ? "体检报告记录" : String(localized: "Saved Reports"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.foregroundStyle(Theme.accent)
                }
            }
        }
        .toggleStyle(GreenSwitch())
    }
}

// MARK: - 3.6 体检前清单（1 分钟问卷 + 风险因素加查项目 + 抽血前停练/停补剂排期与通知）
struct PreCheckupView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var reminderScheduled = false

    var body: some View {
        let result = HealthPlanner.buildPreCheckup(
            profile: store.preCheckupProfile,
            latestReport: store.sortedLabReports.first,
            workouts: store.workouts,
            supplements: store.supplements
        )

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        GlassCapsuleButton(String(localized: "Close"), tint: .primary, weight: .medium) { dismiss() }
                        Spacer()
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(AppLang.isChinese ? "按训练习惯、上次报告与用药自动定制" : "Tailored from your workouts, supplements, and last report")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Text(AppLang.isChinese ? "体检前清单" : String(localized: "Pre-Checkup Checklist"))
                            .font(.system(size: 32, weight: .bold))
                    }

                    // 1 分钟问卷
                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            DatePicker(
                                AppLang.isChinese ? "计划体检日期" : "Planned Exam Date",
                                selection: Binding(
                                    get: { Day.date(store.preCheckupProfile.examDate) },
                                    set: { store.preCheckupProfile.examDate = Day.str($0) }
                                ),
                                displayedComponents: .date
                            )
                            GlassDivider()
                            HStack {
                                Text(AppLang.isChinese ? "性别" : "Sex")
                                Spacer()
                                Picker("", selection: $store.preCheckupProfile.sex) {
                                    Text(AppLang.isChinese ? "男" : "Male").tag("male")
                                    Text(AppLang.isChinese ? "女" : "Female").tag("female")
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 120)
                            }
                            GlassDivider()
                            Toggle(AppLang.isChinese ? "纯素 / 少吃红肉海鲜" : "Vegetarian / Low Red Meat", isOn: $store.preCheckupProfile.vegetarian)
                            Toggle(AppLang.isChinese ? "室内办公为主、户外日照少" : "Mostly Indoors / Low Sunlight", isOn: $store.preCheckupProfile.lowSunlight)
                            Toggle(AppLang.isChinese ? "长期服用二甲双胍" : "Taking Metformin", isOn: $store.preCheckupProfile.takingMetformin)
                            Toggle(AppLang.isChinese ? "长期服用奥美拉唑类抑酸药" : "Taking PPI Acid Reducers", isOn: $store.preCheckupProfile.takingPPI)
                            Toggle(AppLang.isChinese ? "在吃生物素 / 复合 B 族" : "Taking Biotin / B-Complex", isOn: $store.preCheckupProfile.takingBiotinOrBComplex)
                            Toggle(AppLang.isChinese ? "近期易疲劳或掉发明显" : "Persistent Fatigue or Hair Shedding", isOn: $store.preCheckupProfile.fatigueOrHairLoss)
                            if store.preCheckupProfile.sex == "female" {
                                Toggle(AppLang.isChinese ? "经量偏多" : "Heavy Menstrual Flow", isOn: $store.preCheckupProfile.heavyMenstrualFlow)
                                Toggle(AppLang.isChinese ? "服用口服避孕药" : "Taking Oral Contraceptives", isOn: $store.preCheckupProfile.takingOralContraceptive)
                            } else {
                                Toggle(AppLang.isChinese ? "本次计划查睾酮激素" : "Checking Testosterone", isOn: $store.preCheckupProfile.checkTestosterone)
                            }
                        }
                        .font(.system(size: 15))
                    }

                    // 建议加查项目
                    if !result.tests.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeaderRow(title: AppLang.isChinese ? "建议加查项目" : String(localized: "Recommended Add-On Tests"))
                            GlassCard(cornerRadius: 28, padding: 16) {
                                VStack(spacing: 0) {
                                    ForEach(Array(result.tests.enumerated()), id: \.element.id) { idx, t in
                                        if idx > 0 { GlassDivider().padding(.vertical, 12) }
                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack(alignment: .firstTextBaseline) {
                                                Text(t.hospitalName)
                                                    .font(.system(size: 16, weight: .semibold))
                                                Spacer(minLength: 6)
                                                Text(t.priorityTitle)
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(t.priority == "mandatory" ? Theme.accent : .secondary)
                                            }
                                            Text((t.fasting ? (AppLang.isChinese ? "需空腹 · " : "Fasting · ") : (AppLang.isChinese ? "无需空腹 · " : "Non-fasting · ")) + t.why)
                                                .font(.system(size: 13))
                                                .foregroundStyle(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 抽血前要停
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderRow(title: AppLang.isChinese ? "抽血前准备与停练时间表" : String(localized: "Pre-Draw Preparation"))
                        GlassCard(cornerRadius: 28, padding: 16) {
                            VStack(spacing: 0) {
                                ForEach(Array(result.pauses.enumerated()), id: \.element.id) { idx, p in
                                    if idx > 0 { GlassDivider().padding(.vertical, 12) }
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(p.title)
                                                .font(.system(size: 16, weight: .medium))
                                            Spacer()
                                            Text(p.stopDateText)
                                                .font(.system(size: 13, weight: .semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(Theme.accent)
                                        }
                                        Text(p.detail)
                                            .font(.system(size: 13))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }

                        AccentCapsuleButton(
                            title: reminderScheduled
                                ? (AppLang.isChinese ? "已排好体检前停练与禁食提醒" : "Pre-Exam Reminders Scheduled")
                                : (AppLang.isChinese ? "开启体检前停练与禁食提醒" : "Schedule Pre-Exam Notifications"),
                            systemImage: "bell",
                            height: 52
                        ) {
                            schedulePreExamNotifications(result.pauses)
                            reminderScheduled = true
                            Haptic.success()
                        }
                    }

                    HealthFooterView()
                }
                .padding(16)
            }
            .background(PageBackground())
            .toolbar(.hidden, for: .navigationBar)
        }
        .toggleStyle(GreenSwitch())
    }

    private func schedulePreExamNotifications(_ pauses: [PreCheckupPauseItem]) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        for p in pauses {
            guard let d = p.notifyDate, d > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = p.title
            content.body = p.detail
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: d)
            center.add(UNNotificationRequest(identifier: "xt.preexam.\(p.id)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }
}

// MARK: - 3.7 血液年龄页（PhenoAge + 9 项指标 + 论文链接 + 隐私安全分享卡片）
struct PhenoAgeView: View {
    @Environment(\.dismiss) private var dismiss
    let report: LabReport
    let previous: LabReport?

    var body: some View {
        let res = PhenoAgeCalculator.evaluate(report: report)
        let prevRes = previous.map { PhenoAgeCalculator.evaluate(report: $0) }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        GlassCapsuleButton(String(localized: "Close"), tint: .primary, weight: .medium) { dismiss() }
                        Spacer()
                        if let age = res.phenoAge, let img = renderShareImage(phenoAge: age, delta: res.delta) {
                            ShareLink(
                                item: Image(uiImage: img),
                                preview: SharePreview("X Training · Blood Age", image: Image(uiImage: img))
                            ) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 40, height: 40)
                                    .glassSurface(in: Circle(), interactive: true)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("PhenoAge · Levine et al., Aging 2018")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Text(AppLang.isChinese ? "血液年龄" : String(localized: "Blood Age"))
                            .font(.system(size: 32, weight: .bold))
                    }

                    GlassCard(cornerRadius: 28, padding: 20) {
                        if let age = res.phenoAge, let delta = res.delta {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(fmtNum(age))
                                        .font(.system(size: 44, weight: .semibold))
                                        .monospacedDigit()
                                    Text(AppLang.isChinese ? "岁" : "yrs")
                                        .font(.system(size: 17))
                                        .foregroundStyle(.secondary)
                                }

                                let deltaText: String = {
                                    if delta < -0.1 {
                                        return AppLang.isChinese ? "比实际年龄（\(report.age) 岁）年轻 \(fmtNum(abs(delta))) 岁" : "\(fmtNum(abs(delta))) yrs younger than chronological (\(report.age))"
                                    } else if delta > 0.1 {
                                        return AppLang.isChinese ? "比实际年龄（\(report.age) 岁）偏高 \(fmtNum(delta)) 岁" : "+\(fmtNum(delta)) yrs vs. chronological (\(report.age))"
                                    }
                                    return AppLang.isChinese ? "与实际年龄（\(report.age) 岁）一致" : "Matches chronological age (\(report.age))"
                                }()
                                Text(deltaText)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(delta <= 0 ? Color(.systemGreen) : Color(.systemRed))

                                if let prevAge = prevRes?.phenoAge {
                                    let diff = ((age - prevAge) * 10).rounded() / 10
                                    Text(AppLang.isChinese ? "上次血液年龄 \(fmtNum(prevAge)) 岁（\(diff <= 0 ? "−" : "+")\(fmtNum(abs(diff)))）" : "Previous \(fmtNum(prevAge)) yrs")
                                        .font(.system(size: 13))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(AppLang.isChinese ? "还差 \(res.missingNames.joined(separator: "、"))，下次体检加查" : "Missing \(res.missingNames.joined(separator: ", ")) — add next checkup")
                                    .font(.system(size: 17, weight: .semibold))
                                Text(AppLang.isChinese ? "PhenoAge 需要完整的 9 项常规血检指标，缺任何一项都不会估算，已自动加入你的「体检前清单」。" : "PhenoAge requires all 9 blood markers without guessing; missing items have been added to your Pre-Checkup Checklist.")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    // 9 项输入指标列表
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderRow(title: AppLang.isChinese ? "9 项输入指标" : "9 Required Biomarkers")
                        GlassCard(cornerRadius: 28, padding: 16) {
                            VStack(spacing: 0) {
                                ForEach(Array(PhenoAgeCalculator.requiredIds.enumerated()), id: \.element.id) { idx, req in
                                    if idx > 0 { GlassDivider().padding(.vertical, 10) }
                                    let found = res.presentInputs.first { $0.indicatorId == req.id }
                                    HStack {
                                        Text(AppLang.isChinese ? req.nameZh : req.nameEn)
                                            .font(.system(size: 15))
                                        Spacer()
                                        if let f = found {
                                            Text(verbatim: "\(fmtNum(f.value)) \(f.unit)")
                                                .font(.system(size: 15, weight: .semibold))
                                                .monospacedDigit()
                                        } else {
                                            Text(AppLang.isChinese ? "未查" : "Missing")
                                                .font(.system(size: 13))
                                                .foregroundStyle(Color(.systemOrange))
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if let url = URL(string: "https://doi.org/10.18632/aging.101414") {
                        Link(destination: url) {
                            GlassCard(cornerRadius: 22, padding: 14) {
                                HStack {
                                    Text(AppLang.isChinese ? "公式和论文：Levine et al., Aging (2018)" : "Formula & Paper: Levine et al., Aging (2018)")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(Theme.accent)
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                        }
                    }

                    HealthFooterView()
                }
                .padding(16)
            }
            .background(PageBackground())
            .toolbar(.hidden, for: .navigationBar)
        }
        .toggleStyle(GreenSwitch())
    }

    // 隐私分享卡：只含年龄数字和 App 名，绝不含具体化验值
    @MainActor
    private func renderShareImage(phenoAge: Double, delta: Double?) -> UIImage? {
        let card = VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: "X").font(.system(size: 26, weight: .black)).italic().foregroundStyle(Theme.heroXGradient)
                Text(verbatim: "TRAINING").font(.system(size: 20, weight: .heavy)).kerning(1.2).foregroundStyle(.white)
            }
            Spacer()
            Text(AppLang.isChinese ? "血液年龄（PhenoAge）" : "PhenoAge Blood Age")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(fmtNum(phenoAge))
                    .font(.system(size: 56, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(AppLang.isChinese ? "岁" : "yrs")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.7))
            }
            if let delta, delta < -0.1 {
                Text(AppLang.isChinese ? "比实际年龄年轻 \(fmtNum(abs(delta))) 岁" : "\(fmtNum(abs(delta))) yrs younger")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(.systemGreen))
            }
            Text(AppLang.isChinese ? "仅供参考，不替代医生诊断" : "For reference only; not medical diagnosis")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.45))
        }
        .padding(28)
        .frame(width: 340, height: 340, alignment: .leading)
        .background(Color(hex: 0x121216))

        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        return renderer.uiImage
    }
}

// MARK: - 3.8 8 周改善计划页
struct ImprovementPlanView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let report: LabReport
    let healthSnap: HealthKitSnapshot

    var body: some View {
        let plan = store.improvementPlan ?? HealthPlanner.buildImprovementPlan(from: report, supplements: store.supplements)
        let elapsedDays = max(0, min(56, Day.between(plan.startDate, Day.today)))
        let progress = Double(elapsedDays) / 56.0

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        GlassCapsuleButton(String(localized: "Close"), tint: .primary, weight: .medium) { dismiss() }
                        Spacer()
                        if store.improvementPlan == nil {
                            GlassCapsuleButton(AppLang.isChinese ? "启动计划" : "Start Plan", tint: Theme.accent, weight: .semibold) {
                                store.startImprovementPlan(plan)
                                Haptic.success()
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "\(plan.startDate) → \(plan.endDate)")
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Text(AppLang.isChinese ? "8 周改善计划" : String(localized: "8-Week Improvement Plan"))
                            .font(.system(size: 32, weight: .bold))
                    }

                    // 8 周进度与周打卡点
                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(AppLang.isChinese ? "第 \(min(8, elapsedDays / 7 + 1)) / 8 周" : "Week \(min(8, elapsedDays / 7 + 1)) of 8")
                                    .font(.system(size: 17, weight: .semibold))
                                Spacer()
                                Text(AppLang.isChinese ? "到期复查：\(plan.endDate)" : "Recheck \(plan.endDate)")
                                    .font(.system(size: 13))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.10))
                                    Capsule().fill(Theme.accent).frame(width: max(10, geo.size.width * max(0.06, progress)))
                                }
                            }
                            .frame(height: 8)

                            HStack(spacing: 8) {
                                ForEach(0..<8, id: \.self) { w in
                                    let done = w <= elapsedDays / 7
                                    Circle()
                                        .fill(done ? Theme.accent : Color.primary.opacity(0.12))
                                        .frame(width: 10, height: 10)
                                }
                                Spacer()
                            }
                        }
                    }

                    // 目标
                    if !plan.goals.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeaderRow(title: AppLang.isChinese ? "复查目标" : String(localized: "Target Biomarkers"))
                            GlassCard(cornerRadius: 28, padding: 16) {
                                VStack(spacing: 0) {
                                    ForEach(Array(plan.goals.enumerated()), id: \.element.id) { idx, g in
                                        if idx > 0 { GlassDivider().padding(.vertical, 10) }
                                        HStack {
                                            Text(g.title)
                                                .font(.system(size: 16, weight: .medium))
                                            Spacer()
                                            Text(AppLang.isChinese ? "基线 \(fmtNum(g.baselineValue))" : "Base \(fmtNum(g.baselineValue))")
                                                .font(.system(size: 13))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 每日任务（自动联动补剂柜与 Apple 健康）
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderRow(title: AppLang.isChinese ? "今日任务" : String(localized: "Today's Tasks"))
                        GlassCard(cornerRadius: 28, padding: 16) {
                            VStack(spacing: 0) {
                                ForEach(Array(plan.tasks.enumerated()), id: \.element.id) { idx, task in
                                    if idx > 0 { GlassDivider().padding(.vertical, 12) }
                                    let autoDone = isAutoCompleted(task)
                                    let manualDone = (store.improvementPlan?.checkedTaskDates[Day.today] ?? []).contains(task.id)
                                    let checked = autoDone || manualDone

                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(task.title)
                                                .font(.system(size: 16, weight: .medium))
                                            Text(task.subtitle)
                                                .font(.system(size: 13))
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button {
                                            Haptic.tap(.medium)
                                            if store.improvementPlan == nil {
                                                store.startImprovementPlan(plan)
                                            }
                                            store.togglePlanTask(task.id, on: Day.today)
                                        } label: {
                                            ZStack {
                                                Circle()
                                                    .fill(checked ? Theme.accent : Color.clear)
                                                    .frame(width: 28, height: 28)
                                                    .overlay(
                                                        Circle().strokeBorder(checked ? Theme.accent : Color.primary.opacity(0.22), lineWidth: 1.5)
                                                    )
                                                if checked {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 13, weight: .bold))
                                                        .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : .white)
                                                }
                                            }
                                        }
                                        .buttonStyle(PressScale())
                                    }
                                }
                            }
                        }
                    }

                    HealthFooterView()
                }
                .padding(16)
            }
            .background(PageBackground())
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                if store.improvementPlan == nil {
                    store.startImprovementPlan(plan)
                }
            }
        }
        .toggleStyle(GreenSwitch())
    }

    private func isAutoCompleted(_ task: HealthImprovementPlan.DailyTask) -> Bool {
        switch task.kind {
        case .daylight:
            return (healthSnap.avgDaylightMinutes7d ?? 0) >= 20
        case .water:
            return (healthSnap.avgWaterML7d ?? 0) >= 2200
        case .supplement:
            let active = store.activeSupplements
            return !active.isEmpty && active.allSatisfy { store.intakeStatus(for: $0.id, on: Day.today) == .taken }
        default:
            return false
        }
    }
}

// MARK: - 3.9 体检日历页（按年龄性别 + KB 规则排期，EventKit 加系统日历）
struct ScreeningCalendarView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let latestReport: LabReport?
    @State private var calDraft: HealthCalendarEventDraft? = nil

    var body: some View {
        let items = HealthPlanner.buildScreeningSchedule(
            age: store.preCheckupProfile.age,
            sex: store.preCheckupProfile.sex,
            latestReport: latestReport
        )

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        GlassCapsuleButton(String(localized: "Close"), tint: .primary, weight: .medium) { dismiss() }
                        Spacer()
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(AppLang.isChinese ? "按年龄、性别与指南周期自动规划" : "Scheduled by age, sex, and clinical guidelines")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Text(AppLang.isChinese ? "体检日历" : String(localized: "Screening Calendar"))
                            .font(.system(size: 32, weight: .bold))
                    }

                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { idx, it in
                                if idx > 0 { GlassDivider().padding(.vertical, 14) }
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(it.title)
                                            .font(.system(size: 16, weight: .semibold))
                                        Spacer(minLength: 8)
                                        Text(it.dueDate)
                                            .font(.system(size: 13))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(it.note)
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                    HStack {
                                        Text(it.source)
                                            .font(.system(size: 12))
                                            .foregroundStyle(.tertiary)
                                        Spacer()
                                        Button {
                                            Haptic.tap()
                                            calDraft = HealthCalendarEventDraft(
                                                title: it.title,
                                                date: Day.date(it.dueDate),
                                                notes: "\(it.note)\n依据：\(it.source)"
                                            )
                                        } label: {
                                            Label(AppLang.isChinese ? "加到日历" : String(localized: "Add to Calendar"), systemImage: "calendar.badge.plus")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(Theme.accent)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    HealthFooterView()
                }
                .padding(16)
            }
            .background(PageBackground())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $calDraft) { d in
                HealthEventEditSheet(draft: d)
            }
        }
        .toggleStyle(GreenSwitch())
    }
}

// MARK: - EventKit 系统日历添加组件 & PDF 文件选择器
struct HealthCalendarEventDraft: Identifiable {
    let id = UUID()
    let title: String
    let date: Date
    let notes: String
}

struct HealthEventEditSheet: UIViewControllerRepresentable {
    let draft: HealthCalendarEventDraft
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let vc = EKEventEditViewController()
        vc.eventStore = store
        let ev = EKEvent(eventStore: store)
        ev.title = draft.title
        let start = Calendar.current.date(bySettingHour: 8, minute: 30, second: 0, of: draft.date) ?? draft.date
        ev.startDate = start
        ev.endDate = start.addingTimeInterval(2 * 3600)
        ev.notes = draft.notes
        ev.addAlarm(EKAlarm(relativeOffset: -3 * 86400)) // 提前 3 天提醒停大重量训练
        ev.addAlarm(EKAlarm(relativeOffset: -12 * 3600)) // 前一晚提醒禁食
        vc.event = ev
        vc.editViewDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: EKEventEditViewController, context: Context) {}

    func makeCoordinator() -> Coord { Coord(dismiss: dismiss) }

    final class Coord: NSObject, EKEventEditViewDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            dismiss()
        }
    }
}

struct PDFDocPicker: UIViewControllerRepresentable {
    let onPick: (URL?) -> Void

    func makeCoordinator() -> Coord { Coord(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let vc = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf, .image], asCopy: true)
        vc.allowsMultipleSelection = false
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coord: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL?) -> Void
        init(onPick: @escaping (URL?) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls.first)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick(nil)
        }
    }
}
