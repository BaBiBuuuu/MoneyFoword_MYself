import SwiftUI
import Charts
import KakeiboCore

/// DD-UI-03 家計簿（UI-02）
struct LedgerView: View {
    @Environment(LedgerData.self) private var data
    @Environment(AppRouter.self) private var router
    @State private var month: YearMonth?

    var body: some View {
        let m = month ?? data.currentMonth
        let summary = data.summary(m)
        let diff = LedgerCalculator.compare(current: summary, previous: data.summary(m.previous))
        let days = groupedByDay(data.transactions(in: m))
        List {
            Section {
                HStack {
                    Button { month = m.previous } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("前の月")
                    Spacer()
                    Text(Fmt.month(m)).font(.headline)
                    Spacer()
                    Button { month = m.next } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel("次の月")
                }
                .buttonStyle(.borderless)
                LabeledContent("支出", value: summary.expense.yen)
                LabeledContent("収入", value: summary.income.yen)
                LabeledContent("収支", value: summary.balance.yen)
                LabeledContent("前月比（支出）", value: (diff > 0 ? "+" : "") + diff.yen)
            }
            if !summary.breakdown.isEmpty {
                // 色はカテゴリごとに固定（DD-UI-13）。名前と金額は下の一覧に必ず並べる
                let scale = colorScale(summary.breakdown)
                Section("支出の内訳") {
                    ZStack {
                        Chart(summary.breakdown, id: \.categoryId) { item in
                            SectorMark(angle: .value("金額", item.amount), innerRadius: .ratio(0.6), angularInset: 1.5)
                                .cornerRadius(3)
                                .foregroundStyle(by: .value("カテゴリ", data.majorName(item.categoryId)))
                        }
                        .chartForegroundStyleScale(domain: scale.names, range: scale.colors)
                        .chartLegend(.hidden)
                        VStack(spacing: 2) {
                            Text("支出").font(.caption).foregroundStyle(.secondary)
                            Text(summary.expense.yen).font(.headline.monospacedDigit())
                        }
                    }
                    .frame(height: 220)
                    .accessibilityHidden(true)
                    ForEach(summary.breakdown, id: \.categoryId) { item in
                        let look = data.look(category: item.categoryId)
                        HStack(spacing: 10) {
                            IconBadge(look: look, size: 28)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(data.majorName(item.categoryId))
                                    Spacer()
                                    Text(item.amount.yen).monospacedDigit()
                                    Text("\(Int((item.ratio * 100).rounded()))%")
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                        .frame(minWidth: 40, alignment: .trailing)
                                }
                                RateBar(rate: item.ratio, color: look.color, height: 5)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            ForEach(days, id: \.day) { group in
                Section(Fmt.day(group.day)) {
                    ForEach(group.items) { t in
                        Button { router.open(.transaction(t.id)) } label: { TransactionRow(t: t) }
                            .tint(.primary)
                    }
                }
            }
        }
        .navigationTitle("家計簿")
        .toolbar {
            Button { router.open(.newTransaction) } label: { Image(systemName: "plus") }
                .accessibilityLabel("取引を追加")
        }
        .refreshable { await data.reload() }
        .task(id: month) { await data.ensureLoaded(month ?? data.currentMonth) }
    }

    /// 円グラフの色の対応（同じ名前は 1 つにまとめる）
    private func colorScale(_ items: [MonthSummary.Item]) -> (names: [String], colors: [Color]) {
        var names: [String] = []
        var colors: [Color] = []
        for item in items {
            let name = data.majorName(item.categoryId)
            if names.contains(name) { continue }
            names.append(name)
            colors.append(data.look(category: item.categoryId).color)
        }
        return (names, colors)
    }

    private func groupedByDay(_ txs: [LedgerTransaction]) -> [(day: Date, items: [LedgerTransaction])] {
        let cal = data.calendar
        let groups = Dictionary(grouping: txs) { cal.startOfDay(for: $0.occurredAt) }
        return groups.keys.sorted(by: >).map { (day: $0, items: groups[$0] ?? []) }
    }
}
