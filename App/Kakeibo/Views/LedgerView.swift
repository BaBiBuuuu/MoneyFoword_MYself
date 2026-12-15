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
                Section("支出の内訳") {
                    Chart(summary.breakdown, id: \.categoryId) { item in
                        SectorMark(angle: .value("金額", item.amount), innerRadius: .ratio(0.55), angularInset: 1)
                            .foregroundStyle(by: .value("カテゴリ", data.categoryName(item.categoryId)))
                    }
                    .frame(height: 220)
                    ForEach(summary.breakdown, id: \.categoryId) { item in
                        LabeledContent(data.categoryName(item.categoryId),
                                       value: "\(item.amount.yen)（\(Int((item.ratio * 100).rounded()))%）")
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

    private func groupedByDay(_ txs: [LedgerTransaction]) -> [(day: Date, items: [LedgerTransaction])] {
        let cal = data.calendar
        let groups = Dictionary(grouping: txs) { cal.startOfDay(for: $0.occurredAt) }
        return groups.keys.sorted(by: >).map { (day: $0, items: groups[$0] ?? []) }
    }
}
