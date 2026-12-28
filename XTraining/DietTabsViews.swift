import SwiftUI
import Charts
import UIKit

// MARK: - 独立 Equatable 饮食行子视图（避免单行变动拖累整张列表重算）

struct DietMealEntryRowView: View, Equatable {
    let name: String
    let subtitle: String
    let kcalText: String

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(kcalText)
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    static func subtitle(for entry: MealEntry) -> String {
        if entry.source.contains("·") || entry.source == "我的食物库" || entry.source == "Food Library" {
            return entry.source
        }
        let unit = entry.name.contains("奶") || entry.name.contains("汁") || entry.name.contains("汤") ? "ml" : "g"
        return "\(fmtNum(entry.grams)) \(unit) · \(entry.source)"
    }
}

struct DietFoodListRowContent: View, Equatable {
    let name: String
    let photoFile: String?
    let subtitle: String
    let kcalText: String

    var body: some View {
        HStack(spacing: 12) {
            FoodThumbView(name: name, photoFile: photoFile, size: 44)
                .equatable()
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(kcalText)
                    .font(.system(size: 17, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(verbatim: "kcal")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

// MARK: - Tab 1：食物库（看图挑，见 DietFoodPicker）

struct DietLibraryTab: View {
    let flow: DietFlowModel
    let tray: DietTrayModel
    let day: String
    let onLogged: (DietMeal) -> Void

    var body: some View {
        DietFoodPicker(
            tray: tray,
            flow: flow,
            day: day,
            isLibrary: true,
            onScan: { flow.launchScan(mode: .singleLabelOrIngredients, preferCameraDirectly: false) },
            onBarcode: { flow.showBarcodeScanner = true },
            onCommitted: onLogged
        )
        .accessibilityIdentifier("dietLibraryView")
        .trackPerfPage("饮食-食物库")
    }
}

// MARK: - Tab 2：记录（独立视图，直接复用 Store.dietTotalByDay 缓存）

struct DietHistoryTab: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @State private var selectedHistoryDay: String = Day.today

    private struct DayPoint: Identifiable {
        let id: String
        let day: String
        let shortLabel: String
        let kcal: Double
        let protein: Double
    }

    private var cardRowBackground: Color {
        scheme == .dark ? Color(white: 0.11) : Color.white
    }

    var body: some View {
        let today = Day.today
        let totalsByDay = store.dietTotalByDay
        let points: [DayPoint] = (0..<7).map { offset in
            let d = Day.add(today, -(6 - offset))
            let tot = totalsByDay[d] ?? .zero
            return DayPoint(
                id: d,
                day: d,
                shortLabel: shortWeekday(d),
                kcal: tot.kcal,
                protein: tot.protein
            )
        }
        let goalKcal = store.dietGoal.kcal
        let maxKcal = max(goalKcal * 1.15, (points.map(\.kcal).max() ?? 0) * 1.15, 500)
        let activeDay = points.contains(where: { $0.day == selectedHistoryDay }) ? selectedHistoryDay : today
        let dayEntries = store.mealEntries(on: activeDay)
        let dayTotal = totalsByDay[activeDay] ?? .zero

        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(AppLang.isChinese ? "近 7 天热量" : "Last 7 Days")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(AppLang.isChinese ? "目标 \(Int(goalKcal.rounded())) kcal" : "Goal \(Int(goalKcal.rounded())) kcal")
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    Chart {
                        ForEach(points) { pt in
                            BarMark(
                                x: .value("Day", pt.id),
                                y: .value("kcal", pt.kcal),
                                width: .ratio(0.54)
                            )
                            .foregroundStyle(pt.day == activeDay ? TileColor.diet : TileColor.diet.opacity(0.42))
                            .cornerRadius(6)
                        }
                        RuleMark(y: .value("Goal", goalKcal))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .foregroundStyle(.secondary.opacity(0.65))
                    }
                    .chartYScale(domain: 0...maxKcal)
                    .chartXAxis {
                        AxisMarks(values: points.map(\.id)) { val in
                            AxisValueLabel {
                                if let s = val.as(String.self), let pt = points.first(where: { $0.id == s }) {
                                    Text(pt.shortLabel)
                                        .font(.system(size: 12, weight: pt.day == activeDay ? .semibold : .regular))
                                        .foregroundStyle(pt.day == activeDay ? .primary : .secondary)
                                }
                            }
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { val in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                                .foregroundStyle(.secondary.opacity(0.18))
                            AxisValueLabel {
                                if let v = val.as(Double.self) {
                                    Text("\(Int(v.rounded()))")
                                        .font(.system(size: 11))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .frame(height: 190)

                    HStack(spacing: 6) {
                        ForEach(points) { pt in
                            let selected = pt.day == activeDay
                            Button {
                                Haptic.tap()
                                withAnimation(.snappy) { selectedHistoryDay = pt.day }
                            } label: {
                                VStack(spacing: 2) {
                                    Text(pt.shortLabel)
                                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? .white : .secondary)
                                    Text(pt.kcal > 0 ? "\(Int(pt.kcal.rounded()))" : "—")
                                        .font(.system(size: 11, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(selected ? .white : .primary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(selected ? TileColor.diet : Color.primary.opacity(0.06))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(cardRowBackground)

            Section {
                if dayEntries.isEmpty {
                    Text(AppLang.isChinese ? "这一天没有饮食记录" : "No entries on this day")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    ForEach(dayEntries) { entry in
                        DietMealEntryRowView(
                            name: entry.name,
                            subtitle: DietMealEntryRowView.subtitle(for: entry),
                            kcalText: "\(Int(entry.total.kcal.rounded()))"
                        )
                        .equatable()
                    }
                }
            } header: {
                HStack {
                    Text(Day.label(activeDay))
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(
                        AppLang.isChinese
                            ? "\(Int(dayTotal.kcal.rounded())) kcal · 蛋白 \(Int(dayTotal.protein.rounded()))g"
                            : "\(Int(dayTotal.kcal.rounded())) kcal · \(Int(dayTotal.protein.rounded()))g P"
                    )
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
                .textCase(nil)
            }
            .listRowBackground(cardRowBackground)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 4, for: .scrollContent)
        .accessibilityIdentifier("dietHistoryView")
        .trackPerfPage("饮食-记录")
    }

    private func shortWeekday(_ day: String) -> String {
        if day == Day.today { return AppLang.isChinese ? "今天" : "Today" }
        let d = Day.date(day)
        let w = Calendar.current.component(.weekday, from: d)
        let zh = ["日", "一", "二", "三", "四", "五", "六"]
        let en = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let idx = max(0, min(6, w - 1))
        return AppLang.isChinese ? "周\(zh[idx])" : en[idx]
    }
}
